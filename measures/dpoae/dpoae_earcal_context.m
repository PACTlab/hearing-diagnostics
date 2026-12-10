function [ctx_f1, ctx_f2, info] = dpoae_earcal_context(save_dir, cfg, tdt, params)
% DPOAE_EARCAL_CONTEXT  Ear cals for the two DPOAE primaries.
%
% DPOAE plays f1 on probe driver 1 (RZ6 output A) and f2 on driver 2
% (output B), BOTH into the same ear, so unlike ABR the driver does not
% follow the ear: each primary uses its own driver's calibration from the
% ear cal for params.ear.
%
% Inputs:
%   save_dir - session folder
%   cfg      - struct from config_load
%   tdt      - struct from tdt_init, or [] for stub mode
%   params   - uses .ear ('left' | 'right') and optional .ear_cal_file
%
% Outputs:
%   ctx_f1, ctx_f2 - from earcal_context, or [] if either is unusable
%   info           - .message   one line for the operator
%                    .warnings  cellstr, including a warning when the two
%                               drivers' cals come from different files
%                               (different probe insertions)

info = struct('message', '', 'warnings', {{}});

pf = '';
if isfield(params, 'ear_cal_file') && ~isempty(params.ear_cal_file)
    pf = params.ear_cal_file;
end

[ctx_f1, i1] = earcal_context(save_dir, cfg, tdt, ...
    struct('ear', params.ear, 'cal_driver', 1, 'ear_cal_file', pf));
[ctx_f2, i2] = earcal_context(save_dir, cfg, tdt, ...
    struct('ear', params.ear, 'cal_driver', 2, 'ear_cal_file', pf));

if isempty(ctx_f1) || isempty(ctx_f2)
    msgs = {};
    if isempty(ctx_f1), msgs{end+1} = ['f1 (driver 1): ' i1.message]; end
    if isempty(ctx_f2), msgs{end+1} = ['f2 (driver 2): ' i2.message]; end
    info.message = strjoin(msgs, ' ');
    ctx_f1 = [];
    ctx_f2 = [];
    return
end

info.warnings = [i1.warnings(:)', i2.warnings(:)'];

if ~strcmp(ctx_f1.source_file, ctx_f2.source_file)
    info.warnings{end+1} = sprintf( ...
        ['The two drivers are calibrated from different ear cal files ' ...
         '(different probe insertions?):\n  f1: %s\n  f2: %s\nRedo the ear cal ' ...
         'for both drivers together.'], ctx_f1.source_file, ctx_f2.source_file);
end

info.message = sprintf('Ear cal %s, drivers 1 and 2, %s ear.', ...
    ctx_f1.target, ctx_f1.ear);

end
