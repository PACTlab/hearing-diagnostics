function tag = earcal_make_file_tag(params)
% EARCAL_MAKE_FILE_TAG  Filename segment for an ear cal run.
%
% Click ear cals: 'D' followed by the drivers measured, e.g. 'D12' or 'D1'.
% earcal_lookup finds click cals by this pattern, so legacy tone-sweep
% files (tagged 'ch1' / 'ch2' by the old ear_cal_gui) are never mistaken
% for them.

if isfield(params, 'drivers') && ~isempty(params.drivers)
    tag = ['D' sprintf('%d', params.drivers)];
elseif isfield(params, 'channel')
    tag = char(params.channel);   % legacy ear_cal_gui, until stage 6 replaces it
else
    tag = '';
end

end
