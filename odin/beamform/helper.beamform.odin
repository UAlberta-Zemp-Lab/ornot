package ornot_beamform

import "core:dynlib"
import "core:log"
import "core:math"
import "core:slice"
import ogl "ornot:beamform/ogl_beamformer"
import "ornot:zbp"

// Loads Ogl Beamformer Library

ogl_lib: dynlib.Library
ogl_lib_loaded: bool

load_ogl_beamformer_lib :: proc(reload := false) {
	when ODIN_OS == .Windows {
		ogl_beamformer_lib_path :: #directory + "../../submodules/ogl_beamforming/out/ogl_beamformer_lib.dll"
	} else when ODIN_OS == .Linux || ODIN_OS == .Darwin {
		ogl_beamformer_lib_path :: #directory + "../../submodules/ogl_beamforming/out/ogl_beamformer_lib.dll"
	}

	if ogl_lib_loaded {
		if reload do unload_ogl_beamformer_lib()
		else do return
	}
	ogl_lib, ogl_lib_loaded = dynlib.load_library(ogl_beamformer_lib_path, true)

	log.infof("Loaded Ogl Beamformer Lib (Shared Memory Version %d)", ogl.get_api_version())
}

unload_ogl_beamformer_lib :: proc() {
	if ogl_lib_loaded do dynlib.unload_library(ogl_lib)
	ogl_lib = nil
}

create_xz_plane_transform :: proc(x_range, z_range: [2]f32, y_position: f32) -> matrix[4, 4]f32 {
    // odinfmt: disable
    return {
        x_range.y - x_range.x, 0, 0, x_range.x,
        0, 0, 1, y_position,
        0, z_range.y - z_range.x, 0, z_range.x,
        0, 0, 0, 1,
    }
    // odinfmt: enable
}

create_yz_plane_transform :: proc(y_range, z_range: [2]f32, x_position: f32) -> matrix[4, 4]f32 {
    // odinfmt: disable
    return {
		0, 0, 1, x_position,
        y_range.y - y_range.x, 0, 0, y_range.x,
        0, z_range.y - z_range.x, 0, z_range.x,
        0, 0, 0, 1,
    }
    // odinfmt: enable
}

create_xy_plane_transform :: proc(x_range, y_range: [2]f32, z_position: f32) -> matrix[4, 4]f32 {
    // odinfmt: disable
    return {
        x_range.y - x_range.x, 0, 0, x_range.x,
        0, y_range.y - y_range.x, 0, y_range.x,
		0, 0, 1, z_position,
        0, 0, 0, 1,
    }
    // odinfmt: enable
}

create_data_descriptor :: proc(header: zbp.Header) -> (descriptor: ogl.DataDescriptor) {
	switch h in header.ptr {
	case ^zbp.HeaderV1:
		descriptor.layout = .RawBuffer
		descriptor.kind = .Int16
		descriptor.contrast_mode = .None
		descriptor.dimensions = h.raw_data_dimension
	case ^zbp.HeaderV2:
		descriptor.layout = .RawBuffer
		descriptor.kind = auto_cast h.raw_data_kind
		descriptor.contrast_mode = auto_cast h.contrast_mode
		descriptor.dimensions = h.raw_data_dimension
	case ^zbp.HeaderV3:
		descriptor.layout = .RawBuffer
		descriptor.kind = auto_cast h.raw_data_kind
		descriptor.contrast_mode = auto_cast h.contrast_mode
		descriptor.dimensions = h.raw_data_dimension
	case ^zbp.HeaderV4:
		log.panicf("Not Implemented!")
	}
	return
}

create_parameter_set :: proc(header: zbp.Header, data_frame_index: u32) -> (param_set: ogl.ParameterSet, ok := true) {
	#partial switch h in header.ptr {
	case nil:
		log.error("Header empty!")
		ok = false
		return
	case ^zbp.HeaderV1:
		update_parameter_set_v1(&param_set, header, data_frame_index) or_return
	case ^zbp.HeaderV2:
		update_parameter_set_v2(&param_set, header, data_frame_index) or_return
	case ^zbp.HeaderV3:
		update_parameter_set_v3(&param_set, header, data_frame_index) or_return
	case ^zbp.HeaderV4:
		update_parameter_set_v4(&param_set, header, data_frame_index) or_return
	case:
		#no_type_assert base := cast(^zbp.BaseHeader)h.(^zbp.HeaderV1)
		log.errorf("Unsupported Version: Major: %d, Minor: %D", base.major, base.minor)
		ok = false
		return
	}

	param_set.transducer_channel_count = zbp.get_element_count(header) or_return

	emission_parameter := zbp.get_emission_parameter(header, data_frame_index) or_return
	switch em in emission_parameter {
	case zbp.EmissionSineParameters:
		param_set.emission_parameters = {
			kind = .Sine,
			sine = {cycles = em.cycles, frequency = em.frequency},
		}
		param_set.input_filter = {
			kind = .Kaiser,
			kaiser = {length = 36, beta = 5.65, cutoff_frequency = 0.5 * em.frequency},
			sampling_frequency = param_set.sampling_frequency / 2,
		}
	case zbp.EmissionChirpParameters:
		param_set.emission_parameters = {
			kind = .Chirp,
			chirp = {duration = em.duration, min_frequency = em.min_frequency, max_frequency = em.max_frequency},
		}
		param_set.input_filter = {
			kind = .MatchedChirp,
			matched_chirp = {
				duration = em.duration,
				min_frequency = em.min_frequency - param_set.demodulation_frequency,
				max_frequency = em.max_frequency - param_set.demodulation_frequency,
			},
			sampling_frequency = param_set.sampling_frequency / 2,
			complex = 1,
		}
	case:
		log.errorf("Unsupported Emission Parameters: %v", param_set)
		ok = false
		return
	}

	param_set.time_offset = zbp.get_time_delay(header, data_frame_index) or_return

	channel_mapping := zbp.get_channel_mapping(header) or_return
	if len(channel_mapping) == 0 {
		channel_mapping = make([]i16, math.sum(param_set.transducer_channel_count[:]), context.temp_allocator)
		for index in 0 ..< cast(i16)len(channel_mapping) do channel_mapping[index] = index
	}
	param_set.channel_mapping = cast([^]u16)raw_data(channel_mapping)

	param_set.sparse_elements = cast([^]u16)raw_data(zbp.get_sparse_elements(header, data_frame_index) or_return)

	return
}

// NOTE(DD): May use the temporary allocator for multi-pointers in param_set
update_parameter_set_v1 :: proc(param_set: ^ogl.ParameterSet, header: zbp.Header, data_frame_index: u32) -> (ok := true) {
	v1: ^zbp.HeaderV1; v1_ok: bool
	if v1, v1_ok = header.ptr.(^zbp.HeaderV1); !v1_ok {
		log.error("Header is not V1!")
		ok = false
		return
	}

	param_set.transducer_tile_count = {1, 1}
	param_set.transducer_transforms = cast([^]f32)&v1.transducer_transform_matrix
	param_set.transducer_element_pitch = v1.transducer_element_pitch

	param_set.data_kind = .Int16
	param_set.contrast_mode = .None

	param_set.data_channel_count = v1.channel_count
	param_set.receive_event_count = v1.receive_event_count
	param_set.sample_count = v1.sample_count

	param_set.acquisition_kind = auto_cast v1.beamform_mode
	param_set.decode_mode = auto_cast v1.decode_mode

	param_set.sampling_mode = ._4X
	param_set.sampling_frequency = v1.sampling_frequency
	param_set.demodulation_frequency = v1.sampling_frequency / 4

	param_set.speed_of_sound = v1.speed_of_sound

	if v1.transmit_mode >= 4 {
		log.errorf("Invalid Transmit Mode!")
		ok = false
		return
	}
	transmit_mode := zbp.transmit_mode_to_standard_encoding[v1.transmit_mode]

	if param_set.acquisition_kind == .RCA_VLS || param_set.acquisition_kind == .RCA_TPW {
		transmit_receive_orientations := non_zero_make([]zbp.TransmitReceiveOrientation, v1.receive_event_count, context.temp_allocator)
		slice.fill(transmit_receive_orientations, auto_cast transmit_mode)
		param_set.transmit_receive_orientations = cast([^]u8)raw_data(transmit_receive_orientations)
		#partial switch param_set.acquisition_kind {
		case .RCA_VLS:
			origin_offsets := make([]f32, v1.receive_event_count, context.temp_allocator)
			copy(origin_offsets, v1.focal_depths[:])
			for &origin_offset, index in origin_offsets {
				origin_offset *= math.cos(math.to_radians(v1.steering_angles[index]))
			}
			param_set.origin_offsets = raw_data(origin_offsets)
		case .RCA_TPW:
			param_set.focus_depths = raw_data(v1.focal_depths[:(v1.receive_event_count)])
			param_set.tilting_angles = raw_data(v1.steering_angles[:(v1.receive_event_count)])
		}
	}

	#partial switch param_set.acquisition_kind {
	case .RCA_VLS:
	case .RCA_TPW:
	case .FORCES:
		fallthrough
	case .UFORCES:
		fallthrough
	case .HERCULES:
		fallthrough
	case .UHERCULES:
		param_set.focus_depths = raw_data(v1.focal_depths[:1])
		param_set.tilting_angles = raw_data(v1.steering_angles[:1])
		param_set.origin_offsets = new(f32, context.temp_allocator)
		param_set.origin_offsets[0] = v1.focal_depths[0] * math.cos(math.to_radians(v1.steering_angles[0]))
		param_set.transmit_receive_orientations = cast(^u8)new(zbp.TransmitReceiveOrientation, context.temp_allocator)
		param_set.transmit_receive_orientations[0] = auto_cast transmit_mode
	case:
		log.panic("%s Not Supported in V1!", param_set.acquisition_kind)
	}

	return
}

update_parameter_set_v2 :: proc(param_set: ^ogl.ParameterSet, header: zbp.Header, data_frame_index: u32) -> (ok := true) {
	v2: ^zbp.HeaderV2; v2_ok: bool
	if v2, v2_ok = header.ptr.(^zbp.HeaderV2); !v2_ok {
		log.error("Header is not V2!")
		ok = false
		return
	}

	param_set.transducer_tile_count = {1, 1}
	param_set.transducer_transforms = cast([^]f32)&v2.transducer_transform_matrix
	param_set.transducer_element_pitch = v2.transducer_element_pitch
	param_set.transducer_channel_count = zbp.get_element_count(header) or_return

	param_set.data_kind = auto_cast v2.raw_data_kind
	param_set.contrast_mode = auto_cast v2.contrast_mode

	param_set.data_channel_count = v2.channel_count
	param_set.receive_event_count = v2.receive_event_count
	param_set.sample_count = v2.sample_count

	param_set.acquisition_kind = auto_cast v2.acquisition_mode
	param_set.decode_mode = auto_cast v2.decode_mode

	param_set.sampling_mode = v2.sampling_mode == .Standard ? ._4X : ._2X
	param_set.sampling_frequency = v2.sampling_frequency
	param_set.demodulation_frequency = v2.demodulation_frequency

	param_set.speed_of_sound = v2.speed_of_sound

	update_parameter_set_acquisition_parameter(
		param_set,
		header,
		v2.receive_event_count,
		v2.raw_data_dimension.z,
		data_frame_index,
		v2.acquisition_parameters_offset,
	) or_return

	return
}

update_parameter_set_v3 :: proc(param_set: ^ogl.ParameterSet, header: zbp.Header, data_frame_index: u32) -> (ok := true) {
	v3: ^zbp.HeaderV3; v3_ok: bool
	if v3, v3_ok = header.ptr.(^zbp.HeaderV3); !v3_ok {
		log.error("Header is not V3!")
		ok = false
		return
	}

	param_set.transducer_tile_count = auto_cast v3.transducer_tile_count
	param_set.transducer_transforms = (zbp.get_header_offset(header, [^]f32, v3.transducer_transforms_offset) or_return)
	param_set.transducer_element_pitch = v3.transducer_element_pitch
	param_set.transducer_channel_count = zbp.get_element_count(header) or_return

	param_set.data_kind = auto_cast v3.raw_data_kind
	param_set.contrast_mode = auto_cast v3.contrast_mode

	// TODO: It is probably simpler to also fill both element counts, and just make a fake channel mapping
	param_set.data_channel_count = v3.channel_count
	param_set.receive_event_count = v3.receive_event_count
	param_set.sample_count = v3.sample_count

	param_set.acquisition_kind = auto_cast v3.acquisition_mode
	param_set.decode_mode = auto_cast v3.decode_mode

	param_set.sampling_mode = v3.sampling_mode == .Standard ? ._4X : ._2X
	param_set.sampling_frequency = v3.sampling_frequency
	param_set.demodulation_frequency =
		(zbp.get_header_offset(header, []f32, v3.demodulation_frequencies_offset, v3.raw_data_dimension.z) or_return)[data_frame_index]

	param_set.speed_of_sound = v3.speed_of_sound

	update_parameter_set_acquisition_parameter(
		param_set,
		header,
		v3.receive_event_count,
		v3.raw_data_dimension.z,
		data_frame_index,
		v3.acquisition_parameters_offset,
	) or_return

	return
}

update_parameter_set_v4 :: proc(param_set: ^ogl.ParameterSet, header: zbp.Header, data_frame_index: u32) -> (ok := true) {
	v4: ^zbp.HeaderV4; v4_ok: bool
	if v4, v4_ok = header.ptr.(^zbp.HeaderV4); !v4_ok {
		log.error("Header is not V4!")
		ok = false
		return
	}

	param_set.transducer_tile_count = auto_cast v4.transducer_tile_count
	param_set.transducer_transforms = (zbp.get_header_offset(header, [^]f32, v4.transducer_transforms_offset) or_return)
	param_set.transducer_element_pitch = v4.transducer_element_pitch
	param_set.transducer_channel_count = zbp.get_element_count(header) or_return

	param_set.data_kind = auto_cast v4.raw_data_kind
	param_set.contrast_mode = auto_cast v4.contrast_mode

	param_set.data_channel_count = max(v4.element_count.x, v4.element_count.y) // TODO (DD): Confirm the meaning of this field
	param_set.receive_event_count = v4.receive_event_count
	param_set.sample_count = v4.sample_count

	param_set.acquisition_kind = auto_cast v4.acquisition_mode
	param_set.decode_mode = auto_cast v4.decode_mode

	param_set.sampling_mode = v4.sampling_mode == .Standard ? ._4X : ._2X
	param_set.sampling_frequency = v4.sampling_frequency
	param_set.demodulation_frequency =
		(zbp.get_header_offset(header, []f32, v4.demodulation_frequencies_offset, v4.data_frame_count) or_return)[data_frame_index]

	param_set.speed_of_sound = v4.speed_of_sound

	update_parameter_set_acquisition_parameter(
		param_set,
		header,
		v4.receive_event_count,
		v4.data_frame_count,
		data_frame_index,
		v4.acquisition_parameters_offset,
	) or_return

	return
}

update_parameter_set_acquisition_parameter :: proc(
	param_set: ^ogl.ParameterSet,
	header: zbp.Header,
	receive_event_count, data_frame_count, data_frame_index: u32,
	acquisition_parameters_offset: i32,
) -> (
	ok := true,
) {
	#partial switch param_set.acquisition_kind {
	case .RCA_VLS:
		acq_param := zbp.get_acquisition_parameter(header, zbp.VLSParameters, data_frame_index) or_return
		param_set.focus_depths = raw_data(zbp.get_header_offset_slice(header, []f32, acq_param.focal_depths_offset, receive_event_count) or_return)
		param_set.origin_offsets = raw_data(zbp.get_header_offset_slice(header, []f32, acq_param.origin_offsets_offset, receive_event_count) or_return)
		param_set.transmit_receive_orientations = cast([^]u8)raw_data(
			zbp.get_header_offset_slice(
				header,
				[]zbp.TransmitReceiveOrientation,
				acq_param.transmit_receive_orientations_offset,
				receive_event_count,
			) or_return,
		)
	case .RCA_TPW:
		acq_param := zbp.get_acquisition_parameter(header, zbp.TPWParameters, data_frame_index) or_return
		param_set.tilting_angles = raw_data(zbp.get_header_offset_slice(header, []f32, acq_param.tilting_angles_offset, receive_event_count) or_return)
		param_set.transmit_receive_orientations = cast([^]u8)raw_data(
			zbp.get_header_offset_slice(
				header,
				[]zbp.TransmitReceiveOrientation,
				acq_param.transmit_receive_orientations_offset,
				receive_event_count,
			) or_return,
		)
	case .FORCES:
		acq_param := zbp.get_acquisition_parameter(header, zbp.FORCESParameters, data_frame_index) or_return
		param_set.focus_depths = &acq_param.transmit_focus.focal_depth
		param_set.tilting_angles = &acq_param.transmit_focus.steering_angle
		param_set.origin_offsets = &acq_param.transmit_focus.origin_offset
		#assert(ODIN_ENDIAN == .Little)
		param_set.transmit_receive_orientations = cast(^u8)&acq_param.transmit_focus.transmit_receive_orientation
	case .UFORCES:
		acq_param := zbp.get_acquisition_parameter(header, zbp.uFORCESParameters, data_frame_index) or_return
		param_set.focus_depths = &acq_param.transmit_focus.focal_depth
		param_set.tilting_angles = &acq_param.transmit_focus.steering_angle
		param_set.origin_offsets = &acq_param.transmit_focus.origin_offset
		#assert(ODIN_ENDIAN == .Little)
		param_set.transmit_receive_orientations = cast(^u8)&acq_param.transmit_focus.transmit_receive_orientation
	case .HERCULES:
		acq_param := zbp.get_acquisition_parameter(header, zbp.HERCULESParameters, data_frame_index) or_return
		param_set.focus_depths = &acq_param.transmit_focus.focal_depth
		param_set.tilting_angles = &acq_param.transmit_focus.steering_angle
		param_set.origin_offsets = &acq_param.transmit_focus.origin_offset
		#assert(ODIN_ENDIAN == .Little)
		param_set.transmit_receive_orientations = cast(^u8)&acq_param.transmit_focus.transmit_receive_orientation
	case .UHERCULES:
		acq_param := zbp.get_acquisition_parameter(header, zbp.uHERCULESParameters, data_frame_index) or_return
		param_set.focus_depths = &acq_param.transmit_focus.focal_depth
		param_set.tilting_angles = &acq_param.transmit_focus.steering_angle
		param_set.origin_offsets = &acq_param.transmit_focus.origin_offset
		#assert(ODIN_ENDIAN == .Little)
		param_set.transmit_receive_orientations = cast(^u8)&acq_param.transmit_focus.transmit_receive_orientation
	case .RACES:
		log.error("Not Implemented!")
		ok = false
	case .EPIC_FORCES:
		log.error("Not Implemented!")
		ok = false
	case .EPIC_UFORCES:
		log.error("Not Implemented!")
		ok = false
	case .EPIC_UHERCULES:
		acq_param := zbp.get_acquisition_parameter(header, zbp.uHERCULESParameters, data_frame_index) or_return
		param_set.focus_depths = &acq_param.transmit_focus.focal_depth
		param_set.tilting_angles = &acq_param.transmit_focus.steering_angle
		param_set.origin_offsets = &acq_param.transmit_focus.origin_offset
		#assert(ODIN_ENDIAN == .Little)
		param_set.transmit_receive_orientations = cast(^u8)&acq_param.transmit_focus.transmit_receive_orientation
	case .Flash:
		log.error("Not Implemented!")
		ok = false
	case .HERO_PA:
		log.error("Not Implemented!")
		ok = false
	case .ULM:
		log.error("Not Implemented!")
		ok = false
	case:
		log.error("Not Implemented!")
		ok = false
	}
	return
}
