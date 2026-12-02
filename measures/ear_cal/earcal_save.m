function [filepath, metadata] = earcal_save(save_dir, metadata, params, meas, ec)
% EARCAL_SAVE  Save one click ear calibration to the session.
%
% One file per click measurement, holding every driver measured. Saved
% through session_save_run, so it is named and logged like any other run:
%
%   <subject>_<date>_EARCAL_<R|L>_D12_run007.mat
%
%   run.params  the ear cal params
%   run.data    meas, the raw measurement (earcal_measure_click)
%   run.result  ec, the computed cal (earcal_compute)
%
% Cals whose checks failed are saved too, since they are a record of what
% happened. earcal_lookup does not return them unless asked to.
%
% Inputs:
%   save_dir  - session folder
%   metadata  - session metadata struct
%   params    - from earcal_default_params, as used for this measurement
%   meas      - from earcal_measure_click
%   ec        - from earcal_compute
%
% Outputs:
%   filepath  - saved file
%   metadata  - updated metadata (total_runs incremented, run logged)

%% --- Consistency ---
% The filename is built from params, but the lookup trusts what is inside
% the file. Refuse to save a file whose name and contents disagree.

if ~isequal(meas.drivers, ec.drivers)
    error('earcal_save:driverMismatch', ...
        'meas has drivers %s but ec has %s.', mat2str(meas.drivers), mat2str(ec.drivers));
end
if ~isequal(params.drivers(:)', meas.drivers)
    error('earcal_save:driverMismatch', ...
        'params.drivers is %s but the measurement used %s.', ...
        mat2str(params.drivers), mat2str(meas.drivers));
end
if ~strcmpi(params.ear, meas.conditions.ear) || ~strcmpi(params.ear, ec.conditions.ear)
    error('earcal_save:earMismatch', ...
        'params.ear is %s but the measurement was made for the %s ear.', ...
        params.ear, meas.conditions.ear);
end

%% --- Save ---

save_params              = params;
save_params.measure_type = 'EARCAL';

[filepath, metadata] = session_save_run(save_dir, metadata, save_params, meas, ec);

end
