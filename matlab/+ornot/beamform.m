function images = beamform(bp, settings)
arguments (Input)
    bp(1, 1) ornot.BeamformParameters
    settings(1,1) ornot.BeamformSettings
end
arguments (Output)
    images(:,:,:) cell
end

% Allocate Section Count x Ensemble Count x Region Count images
images_size = [bp.data_frame_count, bp.ensemble_count, numel(settings.regions)];
if nargout ~= 0
    images = cell(images_size);
else
    images = {};
end

data = bp.data;
if isa(data, 'double')
    data = single(data);
end
switch class(data)
    case 'int16'
        if isreal(data)
            dataKind = OGLBeamformerDataKind.Int16;
        else
            dataKind = OGLBeamformerDataKind.Int16Complex;
        end
    case 'single'
        if isreal(data)
            dataKind = OGLBeamformerDataKind.Float32;
        else
            dataKind = OGLBeamformerDataKind.Float32Complex;
        end
    otherwise
        error('ornot:beamform:UnsupportedDataKind', ...
            'Unsupported raw data class: %s', class(data));
end

% TODO(DD): Add Data conversion / use of data descriptor

descriptor = OGLBeamformerDataDescriptor;
descriptor.layout        = OGLBeamformerDataLayout.RawBuffer;
descriptor.kind          = dataKind;
descriptor.contrast_mode = bp.contrast_mode;
descriptor.dimensions    = bp.raw_data_dimension;
descriptor.dimensions(3:4) = 1;

% Regions with the same output size share a parameter register, so each size is pushed once per data frame.
% NOTE(DD): This is not a reason to have 50 different region types. Keep it within sensible limits
regionOutputPoints = reshape([settings.regions.output_points], 3, []).';
[groupOutputPoints, ~, regionGroups] = unique(regionOutputPoints, 'rows', 'stable');
groupCount = size(groupOutputPoints, 1);

calllib('ogl_beamformer_lib', 'beamformer_set_global_timeout', uint32(settings.timeout_milliseconds));

% NOTE(DD): Our outer most loop is data frames so we can reuse parameter sets
for data_frame_index = 1:bp.raw_data_dimension(3)
    [parameterSet, pushParameters] = ornot.OGLBeamformerParameterSetFromParameters( ...
        bp, settings, data_frame_index);
    parameterSet.data_kind = dataKind;
    parameterSet.output_points(4) = settings.average_frame;
    complexOutput = bitand(parameterSet.reconstruction_flags, uint32(OGLBeamformerReconstructionFlags.Demodulate)) ~= 0;

    for group_index = 1:groupCount
        parameterSet.output_points(1:3) = groupOutputPoints(group_index, :);
        pushParameterRegister(toLibraryParameterSet(parameterSet), uint32(group_index - 1));
    end

    for ensemble_index = 1:bp.raw_data_dimension(4)
        frame = data(:, :, data_frame_index, ensemble_index);

        % NOTE(DD): Each register holds its own copy of the data, so the first region of each size uploads it
        for group_index = 1:groupCount
            groupRegions = find(regionGroups == group_index);
            for k = 1:numel(groupRegions)
                region_index = groupRegions(k);
                region = settings.regions(region_index);
                pushParameters.voxel_transform = single(region.das_voxel_transform(:));

                upload = [];
                if k == 1
                    upload = frame;
                end

                beamformed = ornot.beamformRegion(uint32(group_index - 1), pushParameters, ...
                    groupOutputPoints(group_index, :), complexOutput, ...
                    Data=upload, DataDescriptor=descriptor, ReadBack=nargout ~= 0);
                if nargout ~= 0
                    images{data_frame_index, ensemble_index, region_index} = beamformed;
                end
            end
        end
    end
end
end

function pushParameterRegister(parameterSet, registerIndex)
ok = calllib('ogl_beamformer_lib', 'beamformer_push_parameter_register', parameterSet, registerIndex);
if ~ok
    errmsg = calllib('ogl_beamformer_lib', 'beamformer_get_last_error_string');
    error('ornot:beamform:LibraryError', 'beamformer error: %s', errmsg);
end
end

function library = toLibraryParameterSet(parameterSet)
% Pointer fields are wrapped as libpointers here because a classdef cannot hold them.
library = struct(parameterSet);
pointerTypes = struct( ...
    'transducer_transforms', 'singlePtr', ...
    'sparse_elements', 'uint16Ptr', ...
    'channel_mapping', 'uint16Ptr', ...
    'focus_depths', 'singlePtr', ...
    'tilting_angles', 'singlePtr', ...
    'origin_offsets', 'singlePtr', ...
    'transmit_receive_orientations', 'uint8Ptr');
fields = fieldnames(pointerTypes);
for field_index = 1:numel(fields)
    name = fields{field_index};
    type = pointerTypes.(name);
    value = library.(name);
    if isempty(value)
        library.(name) = libpointer(type);
    else
        library.(name) = libpointer(type, value);
    end
end
end
