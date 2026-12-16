function tref = abr_time_reference(cfg, params)
% ABR_TIME_REFERENCE  Which time zero ABR waveforms are displayed against.
%
%   tref = abr_time_reference(cfg, params)
%
% Saved data always keep BOTH time axes, so this choice never alters data:
%   t_ms           re ELECTRICAL onset (after AD delay alignment)
%   t_ms_acoustic  re sound arriving at the probe tip
%                  = t_ms - acoustic delay of the driver(s) used
%
% params.latency_ref selects the DISPLAY axis (and any latency picking):
%   'acoustic'   (default) latencies re sound at the ear
%   'electrical' latencies re electrical onset - matches norms that
%                were collected without a tube correction
%
% Output tref:
%   .ref                'acoustic' | 'electrical'
%   .shift_ms           subtract from t_ms to get the display axis
%   .acoustic_delay_ms  delay of the driver(s) used (always filled)
%   .drivers            probe driver(s), from probe_driver_for_ear
%   .source, .probe_id  provenance from config
%   .label              x-axis label for the display axis
%   .warnings           cell of strings

tref.warnings = {};

if isfield(params, 'latency_ref') && ~isempty(params.latency_ref)
    ref = lower(params.latency_ref);
else
    ref = 'acoustic';
end
if ~ismember(ref, {'acoustic', 'electrical'})
    error('abr_time_reference:badRef', ...
        'params.latency_ref must be ''acoustic'' or ''electrical'' (got ''%s'').', ref);
end

drivers = probe_driver_for_ear(params);
d = zeros(size(drivers));
for k = 1:numel(drivers)
    [d(k), info] = config_probe_acoustic_delay(cfg, drivers(k));
end

if numel(d) > 1 && abs(d(1) - d(2)) > 0.02
    tref.warnings{end+1} = sprintf( ...
        ['Drivers 1 and 2 have different acoustic delays (%.3f / %.3f ms); ' ...
         'binaural display uses the mean, %.3f ms.'], d(1), d(2), mean(d));
end

tref.ref               = ref;
tref.drivers           = drivers;
tref.acoustic_delay_ms = mean(d);
tref.source            = info.source;
tref.probe_id          = info.probe_id;

if strcmp(ref, 'acoustic')
    tref.shift_ms = tref.acoustic_delay_ms;
    tref.label    = 'Time re sound at probe tip (ms)';
else
    tref.shift_ms = 0;
    tref.label    = 'Time re electrical onset (ms)';
end
end
