function err = dpoae_validate_params(params)
% DPOAE_VALIDATE_PARAMS  Check DPOAE parameters before acquisition.
%
% Returns an empty char if valid, otherwise every problem found, one per
% line. Covers what would otherwise fail part-way through a run: blank GUI
% fields (which read as NaN), an unsupported cal type, and a sweep that
% makes no sense.

E = {};

required = {'stim_type', 'ear', 'cal_type', 'level_f1_dB', 'level_f2_dB', 'ratio'};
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

if ~(isnumeric(params.ratio) && isscalar(params.ratio) && isfinite(params.ratio) && params.ratio > 1)
    E{end+1} = 'F2/F1 ratio must be a number greater than 1.';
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

err = strjoin(E, newline);

end

function E = checkFinite(E, v, name)
if ~(isnumeric(v) && isscalar(v) && isreal(v) && isfinite(v))
    E{end+1} = sprintf('%s must be a single finite number (blank fields read as NaN).', name);
end
end

function out = ternary(c, a, b)
if c, out = a; else, out = b; end
end
