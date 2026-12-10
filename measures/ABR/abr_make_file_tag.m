function tag = abr_make_file_tag(params)
% ABR_MAKE_FILE_TAG  Returns the measure-specific filename segment for ABR.
% e.g. '8000Hz_80dB' or 'click_70dB' or '8000Hz_80-20dB'

switch lower(params.stim_type)
    case 'click'
        freq_str = 'click';
    case 'chirp'
        freq_str = 'chirp';
    otherwise
        freq_str = sprintf('%dHz', round(params.frequency_hz));
end

levels = params.levels_dbspl;

% Say which kind of level the number is. An 80 dB attenuation and an
% 80 dB FPL run are very different recordings.
unit = 'dB';
if isfield(params, 'cal_type')
    switch lower(params.cal_type)
        case 'fpl', unit = 'dBFPL';
        case 'spl', unit = 'dBSPL';
    end
end
if isscalar(levels)
    level_str = sprintf('%d%s', round(levels), unit);
else
    level_str = sprintf('%d-%d%s', round(max(levels)), round(min(levels)), unit);
end

tag = sprintf('%s_%s', freq_str, level_str);
end