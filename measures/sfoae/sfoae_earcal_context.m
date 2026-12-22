function [ctx_probe, ctx_supp, info] = sfoae_earcal_context(save_dir, cfg, tdt, params)
% SFOAE_EARCAL_CONTEXT  Ear cals for the SFOAE probe and suppressor.
%
% The probe plays on driver 1 (RZ6 output A) and the suppressor on driver
% 2 (output B), both into the same ear, so each uses its own driver's
% calibration from the ear cal for params.ear. Same logic as
% dpoae_earcal_context, with SFOAE names in the messages.
%
% Outputs:
%   ctx_probe, ctx_supp - from earcal_context, or [] if either is unusable
%   info                - .message, .warnings (as dpoae_earcal_context)

info = struct('message', '', 'warnings', {{}});

pf = '';
if isfield(params, 'ear_cal_file') && ~isempty(params.ear_cal_file)
    pf = params.ear_cal_file;
end

[ctx_probe, i1] = earcal_context(save_dir, cfg, tdt, ...
    struct('ear', params.ear, 'cal_driver', 1, 'ear_cal_file', pf));
[ctx_supp, i2] = earcal_context(save_dir, cfg, tdt, ...
    struct('ear', params.ear, 'cal_driver', 2, 'ear_cal_file', pf));

if isempty(ctx_probe) || isempty(ctx_supp)
    msgs = {};
    if isempty(ctx_probe), msgs{end+1} = ['probe (driver 1): ' i1.message]; end
    if isempty(ctx_supp),  msgs{end+1} = ['suppressor (driver 2): ' i2.message]; end
    info.message = strjoin(msgs, ' ');
    ctx_probe = [];
    ctx_supp  = [];
    return
end

info.warnings = [i1.warnings(:)', i2.warnings(:)'];

if ~strcmp(ctx_probe.source_file, ctx_supp.source_file)
    info.warnings{end+1} = sprintf( ...
        ['The two drivers are calibrated from different ear cal files ' ...
         '(different probe insertions?):\n  probe: %s\n  suppressor: %s\nRedo the ' ...
         'ear cal for both drivers together.'], ctx_probe.source_file, ctx_supp.source_file);
end

info.message = sprintf('Ear cal %s, drivers 1 and 2, %s ear.', ...
    ctx_probe.target, ctx_probe.ear);
end
