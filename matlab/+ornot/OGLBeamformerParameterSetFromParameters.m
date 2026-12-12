function [parameterSet, pushParameters] = OGLBeamformerParameterSetFromParameters(parameters, settings, section_number)
arguments (Input)
    parameters(1,1)     ornot.BeamformParameters
    settings(1,1)       ornot.BeamformSettings
    section_number(1,1) uint16
end
arguments (Output)
    parameterSet(1,1)   OGLBeamformerParameterSet
    pushParameters(1,1) OGLBeamformerPushParameters
end

% TODO(DD): Use element count, data frame count, channel count

eventCount = double(parameters.receive_event_count);

parameterSet = OGLBeamformerParameterSet;
parameterSet.sampling_frequency       = parameters.sampling_frequency;
parameterSet.demodulation_frequency   = parameters.demodulation_frequencies(section_number);
parameterSet.speed_of_sound           = parameters.speed_of_sound;
parameterSet.time_offset              = parameters.time_delays(section_number);
parameterSet.transducer_element_pitch = parameters.transducer_element_pitch;
parameterSet.transducer_channel_count = uint16([parameters.channel_count, parameters.channel_count]);
parameterSet.transducer_tile_count    = uint16([1, 1]);
parameterSet.data_channel_count       = parameters.channel_count;
parameterSet.receive_event_count      = parameters.receive_event_count;
parameterSet.sample_count             = parameters.sample_count;
parameterSet.decimation_rate          = settings.decimation_rate;
parameterSet.f_number                 = settings.receive_fnumber;
parameterSet.interpolation_mode       = settings.interpolation_mode;
parameterSet.reconstruction_flags     = reconstructionFlags(settings);
parameterSet.input_filter             = inputFilter(parameters, section_number);
parameterSet.transducer_transforms    = single(reshape(parameters.transducer_transform_matrices(:,:,1), 1, []));

switch parameters.decode_mode
    case ZBP.DecodeMode.None
        parameterSet.decode_mode = OGLBeamformerDecodeMode.None;
    case ZBP.DecodeMode.Hadamard
        parameterSet.decode_mode = OGLBeamformerDecodeMode.Hadamard;
    otherwise
        error('ornot:OGLBeamformerParameterSetFromParameters:UnsupportedDecodeMode', ...
            'Unsupported decode mode: %s', string(parameters.decode_mode));
end

switch parameters.contrast_mode
    case ZBP.ContrastMode.None
        parameterSet.contrast_mode = OGLBeamformerContrastMode.None;
    case ZBP.ContrastMode.A1S2
        parameterSet.contrast_mode = OGLBeamformerContrastMode.A1S2;
    otherwise
        error('ornot:OGLBeamformerParameterSetFromParameters:UnsupportedContrastMode', ...
            'Unsupported contrast mode: %s', string(parameters.contrast_mode));
end

switch parameters.sampling_mode
    case ZBP.SamplingMode.Standard
        parameterSet.sampling_mode = OGLBeamformerSamplingMode.m4X;
    case ZBP.SamplingMode.Bandpass
        parameterSet.sampling_mode = OGLBeamformerSamplingMode.m2X;
    otherwise
        error('ornot:OGLBeamformerParameterSetFromParameters:UnsupportedSamplingMode', ...
            'Unsupported sampling mode: %s', string(parameters.sampling_mode));
end

if ~isempty(parameters.emission_descriptors) && ~isempty(parameters.emission_parameters)
    emissionDescriptor = parameters.emission_descriptors(section_number);
    emissionParameters = parameters.emission_parameters{emissionDescriptor};
    switch class(emissionParameters) % TODO(DD): I think we have to use OGLBeamformer.EmissionKind
        case 'ZBP.EmissionSineParameters'
            parameterSet.emission_parameters.kind = uint32(OGLBeamformerEmissionKind.Sine);
        case 'ZBP.EmissionChirpParameters'
            parameterSet.emission_parameters.kind = uint32(OGLBeamformerEmissionKind.Chirp);
        otherwise
            error('ornot:OGLBeamformerParameterSetFromParameters:InvalidParameter', ...
                "Unsupported EmissionType!");
    end
    parameterSet.emission_parameters.data = emissionParameters.toBytes();
end

if ~isempty(parameters.channel_mapping)
    channelMapping = parameters.channel_mapping(1:parameters.raw_data_dimension(2));
else
    channelMapping = 0:(parameters.raw_data_dimension(2) - 1);
end
parameterSet.channel_mapping = uint16(channelMapping(:).');

if ~isempty(parameters.sparse_elements)
    sparse = reshape(parameters.sparse_elements, ...
        parameters.receive_event_count - 1, parameters.data_frame_count);
    parameterSet.sparse_elements = uint16(sparse(:, section_number).');
else
    parameterSet.sparse_elements = [];
end

pushParameters = OGLBeamformerPushParameters;

switch parameters.acquisition_kind
    case ZBP.AcquisitionKind.RCA_VLS
        parameterSet.acquisition_kind = OGLBeamformerAcquisitionKind.RCA_VLS;
        focalDepths   = parameters.focal_depths(1:eventCount, section_number);
        originOffsets = parameters.origin_offsets(1:eventCount, section_number);
        orientations  = parameters.transmit_receive_orientations(1:eventCount, section_number);
        parameterSet.focus_depths = single(focalDepths.');
        parameterSet.origin_offsets = single(originOffsets.');
        parameterSet.transmit_receive_orientations = uint8(orientations.');
        pushParameters.focus_depth = single(focalDepths(1));
        pushParameters.origin_offset = single(originOffsets(1));
        pushParameters.transmit_receive_orientation = uint16(orientations(1));
    case ZBP.AcquisitionKind.RCA_TPW
        parameterSet.acquisition_kind = OGLBeamformerAcquisitionKind.RCA_TPW;
        tiltingAngles = parameters.tilting_angles(1:eventCount, section_number);
        orientations  = parameters.transmit_receive_orientations(1:eventCount, section_number);
        parameterSet.tilting_angles = single(tiltingAngles.');
        parameterSet.transmit_receive_orientations = uint8(orientations.');
        pushParameters.focus_depth = single(Inf);
        pushParameters.steering_angle = single(tiltingAngles(1));
        pushParameters.transmit_receive_orientation = uint16(orientations(1));
    case ZBP.AcquisitionKind.EPIC_FORCES % TODO: Temporary approximation for visualization purposes.
        parameterSet.acquisition_kind = OGLBeamformerAcquisitionKind.FORCES;
        transmitFoci = parameters.transmit_foci(section_number, :);
        parameterSet.focus_depths = single([transmitFoci.focal_depth]);
        parameterSet.tilting_angles = single([transmitFoci.steering_angle]);
        parameterSet.origin_offsets = zeros(1, eventCount, 'single');
        parameterSet.transmit_receive_orientations = uint8([transmitFoci.transmit_receive_orientation]);
        centerFocus = transmitFoci(ceil(end/2));
        pushParameters.focus_depth = single(centerFocus.focal_depth);
        pushParameters.steering_angle = single(centerFocus.steering_angle);
        pushParameters.transmit_receive_orientation = uint16(centerFocus.transmit_receive_orientation);
    case ZBP.AcquisitionKind.HERO_PA
        parameterSet.acquisition_kind = OGLBeamformerAcquisitionKind.HERO_PA;
        orientation = parameters.acquisition_parameters(section_number).transmit_receive_orientation;
        parameterSet.transmit_receive_orientations = repmat(uint8(orientation), 1, eventCount);
        pushParameters.transmit_receive_orientation = uint16(orientation);
    case {ZBP.AcquisitionKind.FORCES, ZBP.AcquisitionKind.UFORCES, ...
            ZBP.AcquisitionKind.HERCULES, ZBP.AcquisitionKind.UHERCULES}
        switch parameters.acquisition_kind
            case ZBP.AcquisitionKind.FORCES
                parameterSet.acquisition_kind = OGLBeamformerAcquisitionKind.FORCES;
            case ZBP.AcquisitionKind.UFORCES
                parameterSet.acquisition_kind = OGLBeamformerAcquisitionKind.UFORCES;
            case ZBP.AcquisitionKind.HERCULES
                parameterSet.acquisition_kind = OGLBeamformerAcquisitionKind.HERCULES;
            case ZBP.AcquisitionKind.UHERCULES
                parameterSet.acquisition_kind = OGLBeamformerAcquisitionKind.UHERCULES;
        end
        transmitFocus = parameters.acquisition_parameters(section_number).transmit_focus;
        parameterSet.focus_depths = repmat(single(transmitFocus.focal_depth), 1, eventCount);
        parameterSet.tilting_angles = repmat(single(transmitFocus.steering_angle), 1, eventCount);
        parameterSet.origin_offsets = repmat(single(transmitFocus.origin_offset), 1, eventCount);
        parameterSet.transmit_receive_orientations = repmat(uint8(transmitFocus.transmit_receive_orientation), 1, eventCount);
        pushParameters.focus_depth = single(transmitFocus.focal_depth);
        pushParameters.steering_angle = single(transmitFocus.steering_angle);
        pushParameters.origin_offset = single(transmitFocus.origin_offset);
        pushParameters.transmit_receive_orientation = uint16(transmitFocus.transmit_receive_orientation);
    otherwise
        error('ornot:OGLBeamformerParameterSetFromParameters:UnsupportedAcquisitionKind', ...
            'Unsupported acquisition kind: %s', string(parameters.acquisition_kind));
end
end

function flags = reconstructionFlags(settings)
flags = uint32(0);
if settings.demodulate
    flags = bitor(flags, uint32(OGLBeamformerReconstructionFlags.Demodulate));
end
if settings.delay_and_sum
    flags = bitor(flags, uint32(OGLBeamformerReconstructionFlags.DAS));
end
if settings.coherency_weighting
    flags = bitor(flags, uint32(OGLBeamformerReconstructionFlags.CoherencyWeighting));
end
end

function filter = inputFilter(parameters, section_number)
filter = OGLBeamformerFilter;
if isempty(parameters.emission_descriptors) || isempty(parameters.emission_parameters)
    return
end
emissionParameters = parameters.emission_parameters{parameters.emission_descriptors(section_number)};
demodulationFrequency = parameters.demodulation_frequencies(section_number);
filter.sampling_frequency = parameters.sampling_frequency / 2;
switch class(emissionParameters)
    case "ZBP.EmissionSineParameters"
        kaiser                  = OGLBeamformerFilterParameters.Kaiser;
        kaiser.length           = 36;
        kaiser.beta             = 5.65;
        kaiser.cutoff_frequency = 0.5*emissionParameters.frequency;

        filter.kind = OGLBeamformerFilterKind.Kaiser;
        filter.data = kaiser.toBytes();
    case "ZBP.EmissionChirpParameters"
        chirp               = OGLBeamformerFilterParameters.MatchedChirp;
        chirp.duration      = emissionParameters.duration;
        chirp.min_frequency = emissionParameters.min_frequency - demodulationFrequency;
        chirp.max_frequency = emissionParameters.max_frequency - demodulationFrequency;

        filter.kind    = OGLBeamformerFilterKind.MatchedChirp;
        filter.data    = chirp.toBytes();
        filter.complex = 1;
end
end
