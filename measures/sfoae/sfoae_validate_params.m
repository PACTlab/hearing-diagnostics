function err = sfoae_validate_params(params)
% SFOAE_VALIDATE_PARAMS  Check SFOAE parameters before acquisition.
%
% Returns an empty char if valid, otherwise every problem found, one per
% line. Same conventions as dpoae_validate_params.

E = {};

required = {'stim_type', 'ear', 'cal_type', 'level_probe_dB', 'level_supp_dB', ...
            'supp_offset_hz', 'fs', 'rise_fall_ms', 'trials', 'auto_stop', ...
            'min_f_hz', 'max_f_hz', 'speed', 'sweepDirection', 'scale', ...
            'buffdur_ms', 'windowDuration_ms', 'npoints', ...
            'noisefreqs_multiplier', 'isi_s'};
missing  = required(~isfield(params, required));
if ~isempty(missing)
    err = sprintf('Missing parameter fields: %s', strjoin(missing, ', '));
    return
end

if ~strcmpi(params.stim_type, 'swept')
    E{end+1} = sprintf('SFOAE supports stim_type swept only, got ''%s''.', params.stim_type);
end
if ~ismember(lower(params.ear), {'left', 'right'})
    E{end+1} = sprintf('ear must be left or right, got ''%s''.', params.ear);
end
if ~ismember(lower(params.cal_type), {'fpl', 'spl'})
    E{end+1} = sprintf('SFOAE needs cal_type FPL or SPL, got ''%s''.', params.cal_type);
end
if isfield(params, 'sweep_cal') && ~isempty(params.sweep_cal) && ...
        ~ismember(lower(params.sweep_cal), {'filter', 'amplitude'})
    E{end+1} = sprintf('sweep_cal must be filter or amplitude, got ''%s''.', params.sweep_cal);
end
if ~ismember(lower(params.scale), {'log', 'linear'})
    E{end+1} = sprintf('scale must be log or linear, got ''%s''.', params.scale);
end

E = checkFinite(E, params.level_probe_dB,    'Probe level');
E = checkFinite(E, params.level_supp_dB,     'Suppressor level');
E = checkFinite(E, params.supp_offset_hz,    'Suppressor offset');
E = checkFinite(E, params.rise_fall_ms,      'Rise/fall');
E = checkFinite(E, params.min_f_hz,          'Min F');
E = checkFinite(E, params.max_f_hz,          'Max F');
E = checkFinite(E, params.speed,             'Sweep rate');
E = checkFinite(E, params.buffdur_ms,        'Buff dur');
E = checkFinite(E, params.windowDuration_ms, 'Analysis window');
E = checkFinite(E, params.isi_s,             'Inter-interval pause');
E = checkCount(E,  params.npoints,           'Analysis points');

ok = @(v) isnumeric(v) && isscalar(v) && isreal(v) && isfinite(v);

if ok(params.min_f_hz) && ok(params.max_f_hz)
    if params.min_f_hz >= params.max_f_hz
        E{end+1} = 'Min F must be below Max F.';
    end
    nm = params.noisefreqs_multiplier;
    if isnumeric(nm) && ~isempty(nm) && all(isfinite(nm(:)))
        if params.max_f_hz * max(nm(:)) >= params.fs / 2
            E{end+1} = sprintf( ...
                ['Max F x the highest noise multiplier (%.0f Hz) must be below ' ...
                 'half the sample rate (%.0f Hz).'], params.max_f_hz * max(nm(:)), params.fs / 2);
        end
    else
        E{end+1} = 'noisefreqs_multiplier must be a vector of finite numbers.';
    end
    if ok(params.supp_offset_hz) && ...
            (params.supp_offset_hz <= 0 || params.supp_offset_hz >= params.min_f_hz)
        E{end+1} = 'Suppressor offset must be above 0 and below Min F (the suppressor is f_probe - offset).';
    end
end

if ok(params.speed) && ok(params.sweepDirection)
    if params.speed == 0
        E{end+1} = 'Sweep rate cannot be zero.';
    elseif ~ismember(params.sweepDirection, [-1 1])
        E{end+1} = 'sweepDirection must be -1 (down) or +1 (up).';
    elseif sign(params.speed) ~= params.sweepDirection
        E{end+1} = sprintf( ...
            ['Sweep direction is %s but the sweep rate is %g. The sign of the ' ...
             'rate sets the direction, so they must agree.'], ...
            ternary(params.sweepDirection == 1, 'up', 'down'), params.speed);
    end
end

if ok(params.windowDuration_ms) && params.windowDuration_ms <= 0
    E{end+1} = 'Analysis window must be longer than 0 ms.';
end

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
