function metadata = dpoae_run(params, save_dir, metadata, tdt, ear_cal, callbacks)
% DPOAE_RUN  Run DPOAE acquisition, swept or discrete.
%
% Inputs:
%   params    - DPOAE params struct from dpoae_default_params / GUI
%   save_dir  - full path to session folder
%   metadata  - session metadata struct
%   tdt       - TDT hardware struct from tdt_init, or [] for stub mode
%   ear_cal   - struct with .f1 and .f2 from dpoae_earcal_context, or []
%               (then it is looked up here from the session)
%   callbacks - struct of function handles for real-time GUI updates:
%                 .update_status(msg)
%                 .update_waveform(result)  result has the fields of
%                     dpoae_online_analysis; for discrete, one value per f2
%                 .should_stop()  returns logical
%               Pass [] to run headless with no display updates.
%
% PRIMARIES: f1 always plays on driver 1 (output A) and f2 on driver 2
% (output B), both into the ear the probe is in. params.ear picks that
% ear, and so which ear cal is used. It never mutes a driver.
%
% TRIALS: with params.auto_stop false, exactly params.trials are run (per
% f2 for discrete). With auto_stop true, trials run until the SNR
% criterion is met (after at least params.minTrials) or params.maxTrials
% is reached. A stopped run saves only the trials it completed.
%
% LEVELS: f1, f2, DP and noise are in dB re 20 uPa RMS, the same
% convention as the requested FPL/SPL, so in SPL mode the measured f1/f2
% should read back at the requested levels.
%
% STUB MODE (tdt = []): the "ear" is synthetic: f1 and f2 at the requested
% levels, a DP at STUB.dp_db and white noise. It tests acquisition,
% analysis and saving, not the calibration (there is no real ear for the
% attenuation to act on). The truth is saved in save_data.stub_truth.
% If the session has no usable ear cal, stub mode runs uncalibrated:
% cal_f1 / cal_f2 are saved with .skipped = true and atten_db = NaN, and
% a warning says so. On hardware a missing ear cal is always an error.

%% --- Validate ---

err = dpoae_validate_params(params);
if ~isempty(err)
    error('dpoae_run:invalidParams', '%s', err);
end

has_callbacks = ~isempty(callbacks);
stub_mode     = isempty(tdt);

if stub_mode
    warning('dpoae_run:stubMode', ...
        'TDT handle is empty — running in stub mode with fake data.');
end

cfg = config_load();

%% --- Shared TDT play/record args ---

Nreps     = 1;
throwAway = 0;
if stub_mode
    delayComp = 0;          % stub data are generated already aligned
else
    % Measured DA+AD loop delay, as in abr_run. Errors if unset rather
    % than silently using 0.
    tdt.ADdelay = config_ad_delay(cfg, tdt);   % local copy; tdt_play_record reads it
    delayComp   = 1;
end

if params.auto_stop
    n_max = params.maxTrials;
else
    n_max = params.trials;
end

STUB = struct('dp_db', 10, 'dp_phase_rad', pi/3, 'noise_db', 20);

%% --- Ear cals for the two primaries ---

[ctx_f1, ctx_f2] = getEarCal();

p1 = params;  p1.levels_dbspl = params.level_f1_dB;
p2 = params;  p2.levels_dbspl = params.level_f2_dB;

stopped = false;

switch lower(params.stim_type)

    %% ============================================================
    case 'swept'
    %% ============================================================

        [stim_out, stim_info] = dpoae_make_stimulus(params);

        sweep_cal = 'filter';
        if isfield(params, 'sweep_cal') && ~isempty(params.sweep_cal)
            sweep_cal = lower(params.sweep_cal);
        end

        % Constant FPL (or SPL) at every instant of each sweep.
        [stim_ch1, cal_f1] = calibrate(stim_out.ch1, p1, ctx_f1, ...
            stim_info.f1_inst_hz, sweep_cal);
        [stim_ch2, cal_f2] = calibrate(stim_out.ch2, p2, ctx_f2, ...
            stim_info.f2_inst_hz, sweep_cal);
        reportCal(sprintf('f1 (%s)', sweep_cal), cal_f1, params.level_f1_dB);
        reportCal(sprintf('f2 (%s)', sweep_cal), cal_f2, params.level_f2_dB);

        n_samp     = numel(stim_ch1);
        all_trials = zeros(n_max, n_samp);
        n_done     = 0;

        for trial_idx = 1:n_max

            if shouldStop()
                stopped = true;
                notify(sprintf('Stopped by user after %d trials.', n_done));
                break
            end

            if stub_mode
                epoch = stubEpoch(stim_info.phi1_inst, stim_info.phi2_inst, n_samp);
            else
                epoch = playRecord(stim_ch1, stim_ch2, cal_f1.atten_db, cal_f2.atten_db, n_samp);
            end

            all_trials(trial_idx, :) = epoch;
            n_done = trial_idx;
            notify(sprintf('Swept trial %d / %d complete.', n_done, n_max));

            % Online analysis needs 2 trials for its artifact statistics.
            if n_done >= 2
                [result, done] = dpoae_online_analysis( ...
                    all_trials(1:n_done, :), stim_info, params);
                showResult(result);
                if done
                    if params.auto_stop && n_done < params.maxTrials
                        notify(sprintf('Auto-stop: SNR criterion met after %d trials.', n_done));
                    end
                    break
                end
            end
        end

        all_trials = all_trials(1:n_done, :);

        if n_done == 0
            notify('No trials completed; nothing saved.');
        else
            % Final analysis on exactly the trials kept.
            [result, ~] = dpoae_online_analysis(all_trials, stim_info, params);
            showResult(result);

            save_data.t_ms          = stim_info.t * 1000;   % stim_info.t is in seconds
            save_data.trials        = all_trials;
            save_data.average       = mean(all_trials, 1);
            save_data.fs            = params.fs;
            save_data.n_trials      = n_done;
            save_data.stopped_early = stopped;
            save_data.stim_info     = stim_info;
            save_data.cal_f1        = cal_f1;
            save_data.cal_f2        = cal_f2;
            save_data.result        = result;
            if stub_mode
                save_data.stub_truth = stubTruth();
            end

            [~, metadata] = session_save_run(save_dir, metadata, params, save_data, result);
            fprintf('Swept DPOAE complete. %d trials saved.\n', n_done);
        end

    %% ============================================================
    case 'discrete'
    %% ============================================================

        [stim_out, stim_info] = dpoae_make_stimulus(params);

        f2_list = params.f2_hz(:)';
        f1_list = f2_list / params.ratio;
        n_freqs = numel(f2_list);
        n_samp  = size(stim_out.ch1, 2);
        t       = stim_info.t;

        % Calibrate every frequency before collecting anything, so an
        % unreachable level is found now rather than at the 4th f2.
        % A pure tone needs one gain, the level curve at its frequency:
        % the 'amplitude' method with a constant frequency gives exactly
        % that. The filter method would add nothing but its own limits.
        stim_ch1 = zeros(n_samp, n_freqs);
        stim_ch2 = zeros(n_samp, n_freqs);
        cal_f1   = cell(1, n_freqs);
        cal_f2   = cell(1, n_freqs);

        for k = 1:n_freqs
            [stim_ch1(:, k), cal_f1{k}] = calibrate(stim_out.ch1(k, :)', p1, ctx_f1, ...
                f1_list(k) * ones(n_samp, 1), 'amplitude');
            [stim_ch2(:, k), cal_f2{k}] = calibrate(stim_out.ch2(k, :)', p2, ctx_f2, ...
                f2_list(k) * ones(n_samp, 1), 'amplitude');
            reportCal(sprintf('f1 = %.0f Hz', f1_list(k)), cal_f1{k}, params.level_f1_dB);
            reportCal(sprintf('f2 = %.0f Hz', f2_list(k)), cal_f2{k}, params.level_f2_dB);
        end

        % Per-f2 summary, NaN until measured. Same field names as the
        % swept result so the GUI plots either.
        nanv   = nan(1, n_freqs);
        result = struct('stim_type', 'discrete', ...
            'freq_f2', f2_list, 'freq_f1', f1_list, 'freq_dp', 2 * f1_list - f2_list, ...
            'dp_amp_dB', nanv, 'noise_amp_dB', nanv, 'f1_amp_dB', nanv, ...
            'f2_amp_dB', nanv, 'SNR', nanv, 'dp_phase_rad', nanv, ...
            'n_trials', zeros(1, n_freqs), 'n_rejected', zeros(1, n_freqs), ...
            'level_ref', 'dB re 20 uPa RMS');
        per_freq   = cell(1, n_freqs);
        all_trials = cell(1, n_freqs);

        for k = 1:n_freqs
            if stopped
                break
            end

            trials_k = zeros(n_max, n_samp);
            n_k      = 0;

            for trial_idx = 1:n_max

                if shouldStop()
                    stopped = true;
                    notify(sprintf('Stopped by user at f2 = %g Hz after %d trials.', ...
                        f2_list(k), n_k));
                    break
                end

                notify(sprintf('Discrete — F2: %g Hz (%d/%d) — trial %d / %d', ...
                    f2_list(k), k, n_freqs, trial_idx, n_max));

                if stub_mode
                    epoch = stubEpoch(f1_list(k) * t, f2_list(k) * t, n_samp);
                else
                    epoch = playRecord(stim_ch1(:, k), stim_ch2(:, k), ...
                        cal_f1{k}.atten_db, cal_f2{k}.atten_db, n_samp);
                end

                trials_k(trial_idx, :) = epoch;
                n_k = trial_idx;

                [res_k, done] = dpoae_discrete_analysis(trials_k(1:n_k, :), t, ...
                    f1_list(k), f2_list(k), params);
                per_freq{k} = res_k;
                result = putResult(result, k, res_k);
                showResult(result);

                if done
                    if params.auto_stop && n_k < params.maxTrials
                        notify(sprintf('F2 %g Hz: SNR criterion met after %d trials.', ...
                            f2_list(k), n_k));
                    end
                    break
                end
            end

            all_trials{k} = trials_k(1:n_k, :);
        end

        n_trials = cellfun(@(x) size(x, 1), all_trials);

        if all(n_trials == 0)
            notify('No trials completed; nothing saved.');
        else
            % Trial counts can differ per f2 (auto-stop, or a stop part-way),
            % so trials and averages are one cell per f2.
            save_data.t_ms          = t * 1000;
            save_data.trials        = all_trials;
            save_data.average       = cellfun(@(x) mean(x, 1), all_trials, 'UniformOutput', false);
            save_data.f2_hz         = f2_list;
            save_data.f1_hz         = f1_list;
            save_data.fs            = params.fs;
            save_data.n_trials      = n_trials;
            save_data.stopped_early = stopped;
            save_data.stim_info     = stim_info;
            save_data.cal_f1        = cal_f1;
            save_data.cal_f2        = cal_f2;
            save_data.per_freq      = per_freq;
            save_data.result        = result;
            if stub_mode
                save_data.stub_truth = stubTruth();
            end

            [~, metadata] = session_save_run(save_dir, metadata, params, save_data, result);
            fprintf('Discrete DPOAE complete. %d of %d frequencies, trials per f2: %s.\n', ...
                nnz(n_trials), n_freqs, mat2str(n_trials));
        end

    otherwise
        error('dpoae_run:unknownStimType', ...
            'Unknown stim_type: %s', params.stim_type);

end   % switch

%% ================================================================
%  CLEANUP
%% ================================================================

if ~stub_mode
    invoke(tdt.RZ, 'ZeroTag', 'datainL');
    invoke(tdt.RZ, 'ZeroTag', 'datainR');
end

%% ================================================================
%  NESTED HELPERS
%% ================================================================

    function [c1, c2] = getEarCal()
        if isstruct(ear_cal) && isfield(ear_cal, 'f1') && isfield(ear_cal, 'f2') ...
                && ~isempty(ear_cal.f1) && ~isempty(ear_cal.f2)
            c1 = ear_cal.f1;
            c2 = ear_cal.f2;
            return
        end
        [c1, c2, ec_info] = dpoae_earcal_context(save_dir, cfg, tdt, params);
        if isempty(c1) || isempty(c2)
            if stub_mode
                % The stub ear ignores attenuation, so nothing depends on
                % the cal. Say so loudly and record it in the run file.
                warning('dpoae_run:stubNoEarCal', ...
                    ['Stub mode with no usable ear calibration (%s). Running ' ...
                     'UNCALIBRATED; the saved cal_f1/cal_f2 are marked skipped.'], ...
                    ec_info.message);
                c1 = [];
                c2 = [];
                return
            end
            error('dpoae_run:noEarCal', 'No usable ear calibration: %s', ec_info.message);
        end
        for wi = 1:numel(ec_info.warnings)
            warning('dpoae_run:earCal', '%s', ec_info.warnings{wi});
        end
    end

    function [y, c] = calibrate(x, p, ctx, inst_f, mode)
    % cal_apply_stimulus, or, in stub mode with no ear cal, the waveform
    % unchanged and a cal record that says it was skipped.
        if ~isempty(ctx)
            [y, c] = cal_apply_stimulus(x, p, ...
                struct('ear_cal', ctx, 'inst_freq_hz', inst_f, 'sweep_cal', mode));
            return
        end
        if ~stub_mode
            error('dpoae_run:noEarCal', 'No ear calibration for this primary.');
        end
        y = x(:);
        c = struct('skipped', true, ...
            'reason', 'stub mode, no usable ear cal in the session', ...
            'atten_db', NaN, 'levels_requested', p.levels_dbspl, ...
            'levels_achieved', NaN, 'level_units', 'uncalibrated (stub)', ...
            'warnings', {{'Not calibrated: stub mode with no ear cal.'}});
    end

    function reportCal(name, c, requested)
        for wi = 1:numel(c.warnings)
            fprintf(2, '  cal %s: %s\n', name, c.warnings{wi});
        end
        notify(sprintf('Calibration %s: %g -> %g %s (atten %g dB).', ...
            name, requested, c.levels_achieved, c.level_units, c.atten_db));
    end

    function epoch = playRecord(s1, s2, a1, a2, n)
        raw   = tdt_play_record(tdt, s1, s2, a1, a2, Nreps, throwAway, delayComp);
        epoch = raw(1, 1:n);
    end

    function epoch = stubEpoch(phi1, phi2, n)
    % Mic voltage of a synthetic ear. Phases in cycles.
        phi1 = phi1(:)';
        phi2 = phi2(:)';
        epoch = volts(params.level_f1_dB) * cos(2 * pi * phi1) + ...
                volts(params.level_f2_dB) * cos(2 * pi * phi2) + ...
                volts(STUB.dp_db) * cos(2 * pi * (2 * phi1 - phi2) + STUB.dp_phase_rad);
        epoch = epoch(1:n) + volts(STUB.noise_db) * randn(1, n);
    end

    function v = volts(level_db)
    % Peak volts at the RZ6 input for a tone of level_db re 20 uPa RMS.
        v = 10^(level_db / 20) * sqrt(2) / params.VtoSPL;
    end

    function s = stubTruth()
        s = struct('f1_db', params.level_f1_dB, 'f2_db', params.level_f2_dB, ...
            'dp_db', STUB.dp_db, 'dp_phase_rad', STUB.dp_phase_rad, ...
            'noise_sigma_db', STUB.noise_db, ...
            'note', 'Synthetic ear: primaries at the requested levels; calibration not exercised.');
    end

    function tf = shouldStop()
        tf = has_callbacks && isfield(callbacks, 'should_stop') && callbacks.should_stop();
    end

    function showResult(r)
        if has_callbacks && isfield(callbacks, 'update_waveform')
            callbacks.update_waveform(r);
            drawnow;
        end
    end

    function notify(msg)
        fprintf('%s\n', msg);
        if has_callbacks && isfield(callbacks, 'update_status')
            callbacks.update_status(msg);
        end
    end

end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function r = putResult(r, k, res_k)
% Copy one f2's analysis into the per-f2 summary.
fields = {'dp_amp_dB', 'noise_amp_dB', 'f1_amp_dB', 'f2_amp_dB', 'SNR', ...
          'dp_phase_rad', 'n_trials', 'n_rejected'};
for i = 1:numel(fields)
    r.(fields{i})(k) = res_k.(fields{i});
end
end
