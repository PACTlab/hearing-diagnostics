function driver = probe_driver_for_ear(params)
% PROBE_DRIVER_FOR_EAR  Probe driver(s) a measure plays through.
%
%   driver = probe_driver_for_ear(params)
%
% THE one place the ear -> driver mapping is written down:
%   'left'  -> driver 1 (RZ6 Out-A)
%   'right' -> driver 2 (RZ6 Out-B)
%   'both'  -> [1 2]
% params.cal_driver (1 or 2), if set, overrides the mapping.
%
% Used by earcal_context (which calibration to look up) and
% abr_time_reference (which driver's acoustic delay applies).

if isfield(params, 'cal_driver') && ~isempty(params.cal_driver)
    driver = params.cal_driver;
    if ~isscalar(driver) || ~ismember(driver, [1 2])
        error('probe_driver_for_ear:badOverride', ...
            'params.cal_driver must be 1 or 2 (got %s).', mat2str(driver));
    end
    return
end

switch lower(params.ear)
    case 'left'
        driver = 1;
    case 'right'
        driver = 2;
    case 'both'
        driver = [1 2];
    otherwise
        error('probe_driver_for_ear:badEar', ...
            'params.ear must be ''left'', ''right'' or ''both'' (got ''%s'').', ...
            params.ear);
end
end
