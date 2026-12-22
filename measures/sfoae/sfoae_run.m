function metadata = sfoae_run(params, save_dir, metadata, tdt, ear_cal, callbacks)
% SFOAE_RUN  Swept SFOAE acquisition (suppression paradigm).
%
% Inputs: as dpoae_run, except
%   ear_cal - struct with .probe and .supp from sfoae_earcal_context, or []
%             (then it is looked up here from the session)
%   callbacks.update_waveform(result) gets the sfoae_online_analysis result
%
% TRIAL: three intervals, each one play/record:
%   1. probe alone        (driver 2 at maximum attenuation, silent)
%   2. suppressor alone   (driver 1 silent), polarity pol
%   3. probe + suppressor (suppressor polarity pol)
% The polarity alternates +1, -1, ... across trials (saved as .flip). SFOAE = 1 + 2 - 3.
%
% TRIALS, LEVELS, STOP and STUB MODE work as in dpoae_run. The stub ear
% has an SFOAE at STUB.sf_db that the suppressor removes fully, plus
% independent noise in every interval; truth in save_data.stub_truth.

%% --- Validate ---

err = sfoae_validate_params(params);
if ~isempty(err)
    error('sfoae_run:invalidParams', '%s', err);
end

has_callbacks = ~isempty(callbacks);
stub_mode     = isempty(tdt);

if stub_mode
    warning('sfoae_run:stubMode', ...
        'TDT handle is empty — running in stub mode with fake data.');
end

cfg = config_load();

%% --- Shared TDT play/record args ---

Nreps     = 1;
throwAway = 0;
ATTEN_OFF = 120;            % RZ6 maximum; the silent driver also plays zeros
if stub_mode
    delayComp = 0;
else
    tdt.ADdelay = config_ad_delay(cfg, tdt);
    delayComp   = 1;
end

if params.auto_stop
    n_max = params.maxTrials;
else
    n_max = params.trials;
end

STUB = struct('sf_db', 10, 'sf_phase_rad', pi/4, 'noise_db', 20, 'suppression', 1);

%% --- Stimulus and calibration ---

[ctx_probe, ctx_supp] = getEarCal();

[stim_out, stim_info] = sfoae_make_stimulus(params);

sweep_cal = 'filter';
if isfield(params, 'sweep_cal') && ~isempty(params.sweep_cal)
    sweep_cal = lower(params.sweep_cal);
end

pP = params;  pP.levels_dbspl = params.level_probe_dB;
pS = params;  pS.levels_dbspl = params.level_supp_dB;

[yP, cal_probe] = calibrate(stim_out.probe, pP, ctx_probe, stim_info.probe_inst_hz, sweep_cal);
[yS, cal_supp]  = calibrate(stim_out.supp,  pS, ctx_supp,  stim_info.supp_inst_hz,  sweep_cal);
reportCal(sprintf('probe (%s)', sweep_cal),      cal_probe, params.level_probe_dB);
reportCal(sprintf('suppressor (%s)', sweep_cal), cal_supp,  params.level_supp_dB);

yP = yP(:);
yS = yS(:);
z  = zeros(size(yP));

%% --- Acquisition ---

n_samp  = numel(yP);
buffs.probe = zeros(n_max, n_samp);
buffs.supp  = zeros(n_max, n_samp);
buffs.both  = zeros(n_max, n_samp);
buffs.flip  = zeros(n_max, 1);
n_done  = 0;
stopped = false;

for trial_idx = 1:n_max

    if shouldStop()
        stopped = true;
        notify(sprintf('Stopped by user after %d trials.', n_done));
        break
    end

    pol = (-1)^(trial_idx + 1);

    if stub_mode
        [eP, eS, eB] = stubEpochs(pol, n_samp);
    else
        eP = playRecord(yP, z, cal_probe.atten_db, ATTEN_OFF, n_samp);
        pause(params.isi_s);
        eS = playRecord(z, pol * yS, ATTEN_OFF, cal_supp.atten_db, n_samp);
        pause(params.isi_s);
        eB = playRecord(yP, pol * yS, cal_probe.atten_db, cal_supp.atten_db, n_samp);
        pause(params.isi_s);
    end

    buffs.probe(trial_idx, :) = eP;
    buffs.supp(trial_idx, :)  = eS;
    buffs.both(trial_idx, :)  = eB;
    buffs.flip(trial_idx)     = pol;
    n_done = trial_idx;
    notify(sprintf('SFOAE trial %d / %d complete.', n_done, n_max));

    if n_done >= 2
        [result, done] = sfoae_online_analysis(keepRows(buffs, n_done), stim_info, params);
        showResult(result);
        if done
            if params.auto_stop && n_done < params.maxTrials
                notify(sprintf('Auto-stop: SNR criterion met after %d trials.', n_done));
            end
            break
        end
    end
end

buffs = keepRows(buffs, n_done);

%% --- Save ---

if n_done == 0
    notify('No trials completed; nothing saved.');
else
    [result, ~] = sfoae_online_analysis(buffs, stim_info, params);
    showResult(result);

    % RZ6 buffers are 32-bit float, so single loses nothing and halves
    % the file (three intervals per trial).
    save_data.t_ms          = stim_info.t * 1000;
    save_data.trials_probe  = single(buffs.probe);
    save_data.trials_supp   = single(buffs.supp);
    save_data.trials_both   = single(buffs.both);
    save_data.flip          = buffs.flip;
    save_data.average_sf    = mean(buffs.probe + buffs.supp - buffs.both, 1);
    save_data.fs            = params.fs;
    save_data.n_trials      = n_done;
    save_data.stopped_early = stopped;
    save_data.stim_info     = stim_info;
    save_data.cal_probe     = cal_probe;
    save_data.cal_supp      = cal_supp;
    save_data.result        = result;
    if stub_mode
        save_data.stub_truth = stubTruth();
    end

    [~, metadata] = session_save_run(save_dir, metadata, params, save_data, result);
    fprintf('Swept SFOAE complete. %d trials saved.\n', n_done);
end

%% --- Cleanup ---

if ~stub_mode
    invoke(tdt.RZ, 'ZeroTag', 'datainL');
    invoke(tdt.RZ, 'ZeroTag', 'datainR');
end

%% ================================================================
%  NESTED HELPERS
%% ================================================================

    function [c1, c2] = getEarCal()
        if isstruct(ear_cal) && isfield(ear_cal, 'probe') && isfield(ear_cal, 'supp') ...
                && ~isempty(ear_cal.probe) && ~isempty(ear_cal.supp)
            c1 = ear_cal.probe;
            c2 = ear_cal.supp;
            return
        end
        [c1, c2, ec_info] = sfoae_earcal_context(save_dir, cfg, tdt, params);
        if isempty(c1) || isempty(c2)
            if stub_mode
                warning('sfoae_run:stubNoEarCal', ...
                    ['Stub mode with no usable ear calibration (%s). Running ' ...
                     'UNCALIBRATED; the saved cal_probe/cal_supp are marked skipped.'], ...
                    ec_info.message);
                c1 = [];
                c2 = [];
                return
            end
            error('sfoae_run:noEarCal', 'No usable ear calibration: %s', ec_info.message);
        end
        for wi = 1:numel(ec_info.warnings)
            warning('sfoae_run:earCal', '%s', ec_info.warnings{wi});
        end
    end

    function [y, c] = calibrate(x, p, ctx, inst_f, mode)
        if ~isempty(ctx)
            [y, c] = cal_apply_stimulus(x, p, ...
                struct('ear_cal', ctx, 'inst_freq_hz', inst_f, 'sweep_cal', mode));
            return
        end
        if ~stub_mode
            error('sfoae_run:noEarCal', 'No ear calibration for this driver.');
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

    function [eP, eS, eB] = stubEpochs(pol, n)
    % Synthetic ear: the SFOAE rides on the probe and is suppressed
    % (by STUB.suppression) when the suppressor plays.
        phP = 2 * pi * stim_info.phi_probe_inst(:)';
        phS = 2 * pi * stim_info.phi_supp_inst(:)';
        probe = volts(params.level_probe_dB) * cos(phP);
        supp  = pol * volts(params.level_supp_dB) * cos(phS);
        sf    = volts(STUB.sf_db) * cos(phP + STUB.sf_phase_rad);
        nz    = @() volts(STUB.noise_db) * randn(1, n);
        eP = probe(1:n) + sf(1:n) + nz();
        eS = supp(1:n) + nz();
        eB = probe(1:n) + supp(1:n) + (1 - STUB.suppression) * sf(1:n) + nz();
    end

    function v = volts(level_db)
        v = 10^(level_db / 20) * sqrt(2) / params.VtoSPL;
    end

    function s = stubTruth()
        s = struct('probe_db', params.level_probe_dB, 'supp_db', params.level_supp_dB, ...
            'sf_db', STUB.sf_db, ...
            'sf_residual_db', STUB.sf_db + 20 * log10(max(STUB.suppression, eps)), ...
            'sf_phase_rad', STUB.sf_phase_rad, 'suppression', STUB.suppression, ...
            'noise_sigma_db', STUB.noise_db, ...
            'note', ['Synthetic ear: probe/suppressor at the requested levels, SFOAE ' ...
                     'fully suppressed in the both interval; calibration not exercised.']);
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

function b = keepRows(b, n)
b.probe = b.probe(1:n, :);
b.supp  = b.supp(1:n, :);
b.both  = b.both(1:n, :);
b.flip  = b.flip(1:n);
end
