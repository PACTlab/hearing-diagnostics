function err = dpoae_validate_params(params)
% DPOAE_VALIDATE_PARAMS  Check DPOAE parameters before acquisition.
%
% Returns an empty char if valid, otherwise every problem found, one per
% line. Covers what would otherwise fail part-way through a run: blank GUI
% fields (which read as NaN), an unsupported cal type, a sweep that
% makes no sense, an unusable discrete F2 list, and trial counts.

E = {};

required = {'stim_type', 'ear', 'cal_type', 'level_f1_dB', 'level_f2_dB', 'ratio', ...
            'fs', 'rise_fall_ms', 'trials', 'auto_stop'};
missing  = required(~isfield(params, required));
if ~isempty(missing)
    err = sprintf('Missing parameter fields: %s', strjoin(missing, ', '));
    return
end

if ~ismember(lower(params.stim_type), {'swept', 'discrete'})
    E{end+1} = sprintf('Unknown stim_type ''%s''. Use swept or discrete.', params.stim_type);
end

% Each primary has its own driver, both in one ear, so the ear is the
% ear the probe is in.
if ~ismember(lower(params.ear), {'left', 'right'})
    E{end+1} = sprintf('ear must be left or right, got ''%s''.', params.ear);
end

if ~ismember(lower(params.cal_type), {'fpl', 'spl'})
    E{end+1} = sprintf('DPOAE needs cal_type FPL or SPL, got ''%s''.', params.cal_type);
end

E = checkFinite(E, params.level_f1_dB, 'F1 level');
E = checkFinite(E, params.level_f2_dB, 'F2 level');

if ~(isnumeric(params.ratio) && isscalar(params.ratio) && isfinite(params.ratio) && ...
        params.ratio > 1 && params.ratio < 2)
    E{end+1} = 'F2/F1 ratio must be a number between 1 and 2 (above 2, 2f1-f2 is below 0 Hz).';
end

E = checkFinite(E, params.rise_fall_ms, 'Rise/fall');

% Trial counts. With auto-stop the run goes from minTrials up to
% maxTrials; without it, exactly trials.
E = checkCount(E, params.trials, 'Trials');
if params.auto_stop
    au = {'minTrials', 'maxTrials', 'SNRcriterion'};
    miss = au(~isfield(params, au));
    if ~isempty(miss)
        E{end+1} = sprintf('Missing auto-stop parameters: %s', strjoin(miss, ', '));
    else
        E = checkCount(E, params.minTrials, 'Min trials');
        E = checkCount(E, params.maxTrials, 'Max trials');
        E = checkFinite(E, params.SNRcriterion, 'SNR criterion');
        if isscalar(params.minTrials) && isscalar(params.maxTrials) && ...
                params.minTrials > params.maxTrials
            E{end+1} = 'Min trials must not exceed max trials.';
        end
    end
end

if isfield(params, 'sweep_cal') && ~isempty(params.sweep_cal) && ...
        ~ismember(lower(params.sweep_cal), {'filter', 'amplitude'})
    E{end+1} = sprintf('sweep_cal must be filter or amplitude, got ''%s''.', params.sweep_cal);
end

if strcmpi(params.stim_type, 'swept')
    sw = {'min_f2_hz', 'max_f2_hz', 'speed', 'buffdur_ms'};
    miss = sw(~isfield(params, sw));
    if ~isempty(miss)
        E{end+1} = sprintf('Missing sweep parameters: %s', strjoin(miss, ', '));
    else
        E = checkFinite(E, params.min_f2_hz,  'Min F2');
        E = checkFinite(E, params.max_f2_hz,  'Max F2');
        E = checkFinite(E, params.speed,      'Sweep rate');
        E = checkFinite(E, params.buffdur_ms, 'Buff dur');
        if isscalar(params.min_f2_hz) && isscalar(params.max_f2_hz) && ...
                isfinite(params.min_f2_hz) && isfinite(params.max_f2_hz) && ...
                params.min_f2_hz >= params.max_f2_hz
            E{end+1} = 'Min F2 must be below Max F2.';
        end
        if isscalar(params.max_f2_hz) && isfinite(params.max_f2_hz) && ...
                params.max_f2_hz >= params.fs / 2
            E{end+1} = sprintf('Max F2 must be below half the sample rate (%.0f Hz).', params.fs / 2);
        end
        if isscalar(params.speed) && isfinite(params.speed)
            if params.speed == 0
                E{end+1} = 'Sweep rate cannot be zero.';
            elseif isfield(params, 'sweepDirection') && ...
                    sign(params.speed) ~= params.sweepDirection
                % In dpoae_make_stimulus the SIGN of the rate sets which way
                % the sweep runs, so a down sweep needs a negative rate.
                E{end+1} = sprintf( ...
                    ['Sweep direction is %s but the sweep rate is %g. In the ' ...
                     'stimulus code the sign of the rate sets the direction ' ...
                     '(a down sweep needs a negative rate), so they must agree.'], ...
                    ternary(params.sweepDirection == 1, 'up', 'down'), params.speed);
            end
        end
    end
end

if strcmpi(params.stim_type, 'discrete')
    dc = {'f2_hz', 'duration_ms'};
    miss = dc(~isfield(params, dc));
    if ~isempty(miss)
        E{end+1} = sprintf('Missing discrete parameters: %s', strjoin(miss, ', '));
    else
        f2 = params.f2_hz;
        if isempty(f2) || ~isnumeric(f2) || ~isvector(f2) || ~isreal(f2) || ...
                any(~isfinite(f2)) || any(f2 <= 0)
            E{end+1} = ['F2 list must be one or more frequencies in Hz, e.g. ' ...
                        '[1000 2000 4000] (blank or unreadable entries read as empty).'];
        elseif any(f2 >= params.fs / 2)
            E{end+1} = sprintf('Every F2 must be below half the sample rate (%.0f Hz).', params.fs / 2);
        end
        E = checkFinite(E, params.duration_ms, 'Duration');
        % dpoae_discrete_analysis skips the ramps plus 5 ms at each end.
        if isscalar(params.duration_ms) && isfinite(params.duration_ms) && ...
                isscalar(params.rise_fall_ms) && isfinite(params.rise_fall_ms)
            usable_ms = params.duration_ms - 2 * (params.rise_fall_ms + 5);
            if usable_ms < 50
                E{end+1} = sprintf( ...
                    ['Duration leaves %.0f ms between the ramps for analysis; at ' ...
                     'least 50 ms is needed (duration - 2 x (rise/fall + 5 ms)).'], usable_ms);
            end
        end
    end
end

err = strjoin(E, newline);

end

function E = checkFinite(E, v, name)
if ~(isnumeric(v) && isscalar(v) && isreal(v) && isfinite(v))
    E{end+1} = sprintf('%s must be a single finite number (blank fields read as NaN).', name);
end
end

function E = checkCount(E, v, name)
if ~(isnumeric(v) && isscalar(v) && isreal(v) && isfinite(v) && v >= 1 && v == round(v))
    E{end+1} = sprintf('%s must be a whole number of 1 or more.', name);
end
end

function out = ternary(c, a, b)
if c, out = a; else, out = b; end
end
