function [ear_cal, info] = earcal_context(save_dir, cfg, tdt, params)
% EARCAL_CONTEXT  The in-ear calibration a measure should use, ready for
% cal_apply_stimulus (as cal_ctx.ear_cal).
%
% Finds the newest usable click ear cal in this session for the ear and
% probe driver the measure will play through (earcal_lookup), and packages
% it with its correction filter and provenance.
%
% Which driver? ABR plays params.ear 'left' on RZ6 output A (probe driver
% 1) and 'right' on output B (probe driver 2), as abr_run does. This is the
% ONE place that mapping is written down. If a measure should use a
% different driver, set params.cal_driver (1 or 2).
%
% Inputs:
%   save_dir - session folder
%   cfg      - struct from config_load
%   tdt      - struct from tdt_init, or [] for stub mode. In stub mode, stub
%              ear cals are accepted; with hardware they never are.
%   params   - measure params. Uses:
%                .ear            'left' | 'right'
%                .cal_driver     optional override, [] = from .ear
%                .ear_cal_file   optional: pin one specific ear cal file
%
% Outputs:
%   ear_cal - struct for cal_apply_stimulus, or [] if none is usable:
%               .ec, .col, .driver, .ear, .target, .source_file,
%               .measured_at, .b, .eq_delay_samples, .filter_ok,
%               .filter_target, .warnings
%   info    - from earcal_lookup, plus .message always set

ear_cal = [];
info    = struct('source', 'none', 'driver_col', NaN, 'message', '', ...
                 'warnings', {{}}, 'rejected', struct('path', {}, 'reasons', {}), ...
                 'unreadable', {{}});

%% --- Which ear and driver ---

switch lower(params.ear)
    case 'left'
        ear_name = 'Left';
        driver   = 1;
    case 'right'
        ear_name = 'Right';
        driver   = 2;
    otherwise
        info.message = sprintf( ...
            ['In-ear calibration needs ear ''left'' or ''right'' (each ' ...
             'driver has its own calibration), not ''%s''.'], params.ear);
        return
end

if isfield(params, 'cal_driver') && ~isempty(params.cal_driver)
    driver = params.cal_driver;
end

%% --- Lookup ---

opts = struct('allow_stub', isempty(tdt));
if isfield(params, 'ear_cal_file') && ~isempty(params.ear_cal_file)
    opts.file = params.ear_cal_file;
end

try
    [ec, path, info] = earcal_lookup(save_dir, cfg, tdt, ear_name, driver, opts);
catch e
    info.message = e.message;
    return
end

if isempty(ec)
    return
end

%% --- Package ---

col = info.driver_col;

ear_cal.ec          = ec;
ear_cal.col         = col;
ear_cal.driver      = driver;
ear_cal.ear         = ear_name;
ear_cal.target      = ec.target;
ear_cal.source_file = path;
ear_cal.measured_at = ec.conditions.measured_at;
ear_cal.warnings    = info.warnings;

ear_cal.b                = [];
ear_cal.eq_delay_samples = 0;
ear_cal.filter_ok        = false;
ear_cal.filter_target    = ec.target;

if isfield(ec, 'filter') && numel(ec.filter) >= col && ec.filter(col).usable
    ear_cal.b                = ec.filter(col).b;
    ear_cal.eq_delay_samples = ec.filter(col).eq_delay_samples;
    ear_cal.filter_ok        = ec.filter(col).ok;
    ear_cal.filter_target    = ec.filter(col).target;
    if ~ec.filter(col).ok
        ear_cal.warnings{end+1} = sprintf( ...
            'This ear cal''s filter had issues: %s', strjoin(ec.filter(col).flags, '; '));
    end
end

end
