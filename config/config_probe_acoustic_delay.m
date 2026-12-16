function [delay_ms, info] = config_probe_acoustic_delay(config, driver)
% CONFIG_PROBE_ACOUSTIC_DELAY  Driver-to-probe-tip acoustic delay, in ms.
%
%   delay_ms = config_probe_acoustic_delay(config, driver)
%   [delay_ms, info] = config_probe_acoustic_delay(config, driver)
%
% config : loaded system config (config_load)
% driver : 1 or 2 (driver 1 = RZ6 Out-A, driver 2 = Out-B). Use the
%          ear -> driver mapping from earcal_context, never hard-code it.
%
% Reads config.equipment.probe.acoustic_delay_ms, which is a property of
% the PROBE (tube length from each driver to the mic plane), not of the
% RZ6. It is distinct from config.hardware ADdelay:
%
%   ADdelay (samples)       electrical DA+AD loop delay. Used to ALIGN
%                           record buffers with play buffers. Rig constant.
%   acoustic_delay_ms       sound travel time driver -> probe tip. Used
%                           only in ANALYSIS (e.g. ABR latency re sound at
%                           the ear). Never used to trim buffers. Changes
%                           when the probe changes.
%
% Do NOT subtract it in probe-cal, ear-cal or OAE level work: the Thevenin
% source is defined at the probe-tip plane, so its phase already contains
% this delay.
%
% Errors (rather than returning 0) if the field is missing or invalid:
% a silent 0 would shift every ABR latency by ~1 ms with no warning.
%
% info.source : provenance string (acoustic_delay_source), or '' if unset
% info.probe_id : config.equipment.probe.id

if ~isfield(config, 'equipment') || ~isfield(config.equipment, 'probe')
    error('config_probe_acoustic_delay:noProbe', ...
        'config.equipment.probe is missing - run config_edit.');
end
probe = config.equipment.probe;

if ~isfield(probe, 'acoustic_delay_ms') || isempty(probe.acoustic_delay_ms)
    error('config_probe_acoustic_delay:missing', ...
        ['config.equipment.probe.acoustic_delay_ms is not set for probe ' ...
         '''%s''. Measure it with rigcheck_acoustic_delay and set it in ' ...
         'config_edit.'], getfield_or(probe, 'id', '?'));
end

d = probe.acoustic_delay_ms(:)';
if ~isnumeric(d) || any(~isfinite(d)) || any(d < 0) || any(d > 10) ...
        || ~ismember(numel(d), [1 2])
    error('config_probe_acoustic_delay:invalid', ...
        ['acoustic_delay_ms must be 1 or 2 values in [0, 10] ms ' ...
         '(got %s).'], mat2str(probe.acoustic_delay_ms));
end
if numel(d) == 1, d = [d d]; end      % scalar applies to both drivers

if ~isscalar(driver) || ~ismember(driver, [1 2])
    error('config_probe_acoustic_delay:badDriver', ...
        'driver must be 1 or 2 (got %s).', mat2str(driver));
end

delay_ms = d(driver);

info.source   = getfield_or(probe, 'acoustic_delay_source', '');
info.probe_id = getfield_or(probe, 'id', '');
end

function v = getfield_or(s, name, default)
if isfield(s, name) && ~isempty(s.(name))
    v = s.(name);
else
    v = default;
end
end
