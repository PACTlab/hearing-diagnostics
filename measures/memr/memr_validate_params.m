function err = memr_validate_params(params)
% MEMR_VALIDATE_PARAMS  Check MEMR parameters before acquisition.
%
% Returns an empty char if valid, otherwise every problem found, one per
% line. Covers what would otherwise fail part-way through a run: blank GUI
% fields (which read as NaN), an unsupported cal type, a stimulus layout
% that does not fit, and the trial count.
%
% Whether the ear cal covers the elicitor band is checked at run time,
% when the ear cal is loaded (see memr_run).

E = {};

required = {'stim_type', 'ear', 'click_cal_type', 'click_level', ...
            'elic_cal_type', 'elic_level_top', 'level_range_db', ...
            'apply_ear_cal', 'elic_bandwidth_hz', 'elic_fc', ...
            'elic_duration_ms', 'pad_samps', 'click_samps', ...
            'click_win_dur_ms', 'trials', 'ThrowAway', 'fs'};
missing = required(~isfield(params, required));
if ~isempty(missing)
    err = sprintf('Missing parameter fields: %s', strjoin(missing, ', '));
    return
end

%% --- Stimulus type and ear ---

if ~ismember(lower(params.stim_type), {'swept', 'discrete'})
    E{end+1} = sprintf('Unknown stim_type ''%s''. Use swept or discrete.', params.stim_type);
elseif strcmpi(params.stim_type, 'discrete')
    E{end+1} = 'Discrete MEMR is not implemented yet. Use swept.';
end

if ~ismember(lower(params.ear), {'left', 'right'})
    E{end+1} = sprintf('ear must be left or right, got ''%s''.', params.ear);
end

%% --- Levels ---

E = checkCal(E, params.click_cal_type, params.click_level, 'Click');
E = checkCal(E, params.elic_cal_type,  params.elic_level_top, 'Elicitor');

if ~(isnumeric(params.level_range_db) && isscalar(params.level_range_db) && ...
        isfinite(params.level_range_db) && params.level_range_db > 0)
    E{end+1} = 'Level range must be a single number above 0 dB.';
elseif params.level_range_db > 90
    % The range is made digitally, inside one waveform. Past about 90 dB
    % the quietest elicitor is only tens of steps of a 24-bit DAC.
    E{end+1} = sprintf(['Level range %.0f dB is too large: the quietest ' ...
        'elicitor would be within a few DAC steps of zero. Use 90 dB or less.'], ...
        params.level_range_db);
end

if ~(islogical(params.apply_ear_cal) || (isnumeric(params.apply_ear_cal) && ...
        isscalar(params.apply_ear_cal)))
    E{end+1} = 'apply_ear_cal must be true or false.';
end

%% --- Elicitor noise ---

E = checkFinite(E, params.elic_bandwidth_hz, 'Elicitor bandwidth');
E = checkFinite(E, params.elic_fc,           'Elicitor center frequency');
E = checkFinite(E, params.elic_duration_ms,  'Elicitor duration');
E = checkFinite(E, params.fs,                'Sample rate');

if allFinite(params.elic_bandwidth_hz, params.elic_fc, params.fs)
    lo = params.elic_fc - params.elic_bandwidth_hz / 2;
    hi = params.elic_fc + params.elic_bandwidth_hz / 2;
    if params.elic_bandwidth_hz <= 0
        E{end+1} = 'Elicitor bandwidth must be above 0 Hz.';
    elseif lo <= 0
        E{end+1} = sprintf(['The elicitor band reaches %.0f Hz. Its lower edge ' ...
            '(center - bandwidth/2) must be above 0 Hz.'], lo);
    elseif hi >= params.fs / 2
        E{end+1} = sprintf(['The elicitor band reaches %.0f Hz, at or above half ' ...
            'the sample rate (%.0f Hz).'], hi, params.fs / 2);
    end
end

if isfinite1(params.elic_duration_ms) && params.elic_duration_ms <= 0
    E{end+1} = 'Elicitor duration must be above 0 ms.';
end

%% --- Click ---

E = checkCount(E, params.click_samps, 'Click samples');
E = checkFinite(E, params.click_win_dur_ms, 'Click window');
E = checkWhole(E, params.pad_samps, 'Pad samples', 0);

%% --- Trials ---

E = checkCount(E, params.trials, 'Trials');
E = checkWhole(E, params.ThrowAway, 'Throw-away trials', 0);

%% --- Swept layout ---

if strcmpi(params.stim_type, 'swept')
    sw = {'total_duration_s', 'n_baseline_clicks'};
    miss = sw(~isfield(params, sw));
    if ~isempty(miss)
        E{end+1} = sprintf('Missing sweep parameters: %s', strjoin(miss, ', '));
    else
        E = checkFinite(E, params.total_duration_s, 'Sweep duration');
        E = checkCount(E, params.n_baseline_clicks, 'Baseline clicks');

        ready = allFinite(params.fs, params.click_win_dur_ms, params.elic_duration_ms, ...
                          params.total_duration_s, params.pad_samps, ...
                          params.click_samps, params.n_baseline_clicks) && ...
                params.fs > 0 && params.click_win_dur_ms > 0 && ...
                params.elic_duration_ms > 0 && params.total_duration_s > 0 && ...
                params.pad_samps >= 0 && params.click_samps >= 1 && ...
                params.n_baseline_clicks >= 1;

        if ready
            g = memr_stim_geometry(params);

            % The click has to fit inside its window.
            last = g.click_first_sample_in_win + params.click_samps - 1;
            if last > g.click_win_samps
                E{end+1} = sprintf(['The click (%d samples starting at sample %d of ' ...
                    'the window) runs past the %d-sample click window. Shorten ' ...
                    'the click or lengthen the window.'], params.click_samps, ...
                    g.click_first_sample_in_win, g.click_win_samps);
            end

            % Needs a few chunks per half to be a sweep at all.
            if g.n_up_chunks < 3
                E{end+1} = sprintf(['Only %d clicks fit in one half of the sweep ' ...
                    '(chunk = pad + click window + elicitor = %.1f ms). Lengthen the ' ...
                    'sweep duration or shorten the elicitor.'], ...
                    g.n_up_chunks, 1000 * g.chunk_samps / params.fs);
            end
        end
    end
end

err = strjoin(E, newline);

end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function E = checkCal(E, cal_type, level, name)
% One stimulus's calibration type and level.
if ~(ischar(cal_type) || (isstring(cal_type) && isscalar(cal_type)))
    E{end+1} = sprintf('%s cal type must be text (atten, FPL or SPL).', name);
    return
end
ct = lower(char(cal_type));
if ~ismember(ct, {'atten', 'fpl', 'spl'})
    E{end+1} = sprintf('%s cal type must be atten, FPL or SPL, got ''%s''.', name, char(cal_type));
    return
end
if ~(isnumeric(level) && isscalar(level) && isreal(level) && isfinite(level))
    E{end+1} = sprintf('%s level must be a single finite number (blank fields read as NaN).', name);
    return
end
if strcmp(ct, 'atten') && level < 0
    E{end+1} = sprintf(['%s level is an attenuation in atten mode: it must be 0 ' ...
        'or more (0 = loudest), got %g.'], name, level);
end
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

function E = checkWhole(E, v, name, minimum)
if ~(isnumeric(v) && isscalar(v) && isreal(v) && isfinite(v) && v >= minimum && v == round(v))
    E{end+1} = sprintf('%s must be a whole number of %d or more.', name, minimum);
end
end

function tf = isfinite1(v)
tf = isnumeric(v) && isscalar(v) && isreal(v) && isfinite(v);
end

function tf = allFinite(varargin)
tf = true;
for i = 1:nargin
    tf = tf && isfinite1(varargin{i});
end
end
