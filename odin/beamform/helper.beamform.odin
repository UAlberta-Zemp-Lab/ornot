package ornot_beamform

import "core:dynlib"
import "core:log"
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

create_xz_plane_transmform :: proc(x_range, z_range: [2]f32, y_position: f32) -> matrix[4, 4]f32 {
    // odinfmt: disable
    return {
        x_range.y - x_range.x, 0, 0, x_range.x,
        0, 0, 1, y_position,
        0, z_range.y - z_range.x, 0, z_range.x,
        0, 0, 0, 1,
    }
    // odinfmt: enable
}

create_parameter_set :: proc(header: zbp.Header, data_frame_index: u32) -> (param_set: ogl.ParameterSet, ok := true) {
	switch h in header.ptr {
	case ^zbp.HeaderV1:
		param_set.transducer_tile_count = {1, 1}
		param_set.transducer_transforms = cast([^]f32)&h.transducer_transform_matrix
		param_set.transducer_element_pitch = h.transducer_element_pitch

		param_set.data_kind = .Int16
		param_set.contrast_mode = .None

		param_set.data_channel_count = h.channel_count
		param_set.receive_event_count = h.receive_event_count
		param_set.sample_count = h.sample_count

		param_set.acquisition_kind = auto_cast h.beamform_mode
		param_set.decode_mode = auto_cast h.decode_mode

		param_set.sampling_mode = ._4X
		param_set.sampling_frequency = h.sampling_frequency
		param_set.demodulation_frequency = h.demodulation_frequency

		param_set.speed_of_sound = h.speed_of_sound
	case ^zbp.HeaderV2:
		param_set.transducer_tile_count = {1, 1}
		param_set.transducer_transforms = cast([^]f32)&h.transducer_transform_matrix
		param_set.transducer_element_pitch = h.transducer_element_pitch

		param_set.data_kind = auto_cast h.raw_data_kind
		param_set.contrast_mode = auto_cast h.contrast_mode

		param_set.data_channel_count = h.channel_count
		param_set.receive_event_count = h.receive_event_count
		param_set.sample_count = h.sample_count

		param_set.acquisition_kind = auto_cast h.acquisition_mode
		param_set.decode_mode = auto_cast h.decode_mode

		param_set.sampling_mode = h.sampling_mode == .Standard ? ._4X : ._2X
		param_set.sampling_frequency = h.sampling_frequency
		param_set.demodulation_frequency = h.demodulation_frequency

		param_set.speed_of_sound = h.speed_of_sound
	case ^zbp.HeaderV3:
		param_set.transducer_tile_count = auto_cast h.transducer_tile_count
		param_set.transducer_transforms = (zbp.get_header_offset(header, [^]f32, h.transducer_transforms_offset) or_return)
		param_set.transducer_element_pitch = h.transducer_element_pitch

		param_set.data_kind = auto_cast h.raw_data_kind
		param_set.contrast_mode = auto_cast h.contrast_mode

		param_set.data_channel_count = h.channel_count
		param_set.receive_event_count = h.receive_event_count
		param_set.sample_count = h.sample_count

		param_set.acquisition_kind = auto_cast h.acquisition_mode
		param_set.decode_mode = auto_cast h.decode_mode

		param_set.sampling_mode = h.sampling_mode == .Standard ? ._4X : ._2X
		param_set.sampling_frequency = h.sampling_frequency
		param_set.demodulation_frequency =
			(zbp.get_header_offset(header, []f32, h.demodulation_frequencies_offset, h.raw_data_dimension.z) or_return)[data_frame_index]

		param_set.speed_of_sound = h.speed_of_sound

	case ^zbp.HeaderV4:
		param_set.transducer_tile_count = auto_cast h.transducer_tile_count
		param_set.transducer_transforms = (zbp.get_header_offset(header, [^]f32, h.transducer_transforms_offset) or_return)
		param_set.transducer_element_pitch = h.transducer_element_pitch

		param_set.data_kind = auto_cast h.raw_data_kind
		param_set.contrast_mode = auto_cast h.contrast_mode

		param_set.data_channel_count = h.element_count[0] // TODO (DD): Confirm the meaning of this field
		param_set.receive_event_count = h.receive_event_count
		param_set.sample_count = h.sample_count

		param_set.acquisition_kind = auto_cast h.acquisition_mode
		param_set.decode_mode = auto_cast h.decode_mode

		param_set.sampling_mode = h.sampling_mode == .Standard ? ._4X : ._2X
		param_set.sampling_frequency = h.sampling_frequency
		param_set.demodulation_frequency =
			(zbp.get_header_offset(header, []f32, h.demodulation_frequencies_offset, h.data_frame_count) or_return)[data_frame_index]

		param_set.speed_of_sound = h.speed_of_sound
	}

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
		}
	case:
	}

	param_set.transducer_channel_count = zbp.get_element_count(header) or_return

	param_set.time_offset = zbp.get_time_delay(header, data_frame_index) or_return

	param_set.channel_mapping = cast([^]u16)raw_data(zbp.get_channel_mapping(header) or_return)
	param_set.sparse_elements = cast([^]u16)raw_data(zbp.get_sparse_elements(header, data_frame_index) or_return)

	switch param_set.acquisition_kind {
	case .RCA_VLS:
		fallthrough
	case .RCA_TPW:
		param_set.focus_depths = raw_data(zbp.get_focus_depths(header, data_frame_index) or_return)
		param_set.tilting_angles = raw_data(zbp.get_tilting_angles(header, data_frame_index) or_return)
		param_set.origin_offsets = raw_data(zbp.get_origin_offsets(header, data_frame_index) or_return)
		param_set.transmit_receive_orientations = cast([^]u8)raw_data(zbp.get_transmit_receive_orientations(header, data_frame_index) or_return)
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
		log.panic("Not Implemented!")
	case .EPIC_FORCES:
		log.panic("Not Implemented!")
	case .EPIC_UFORCES:
		log.panic("Not Implemented!")
	case .EPIC_UHERCULES:
		acq_param := zbp.get_acquisition_parameter(header, zbp.uHERCULESParameters, data_frame_index) or_return
		param_set.focus_depths = &acq_param.transmit_focus.focal_depth
		param_set.tilting_angles = &acq_param.transmit_focus.steering_angle
		param_set.origin_offsets = &acq_param.transmit_focus.origin_offset
		#assert(ODIN_ENDIAN == .Little)
		param_set.transmit_receive_orientations = cast(^u8)&acq_param.transmit_focus.transmit_receive_orientation
	case .Flash:
		log.panic("Not Implemented!")
	case .HERO_PA:
		log.panic("Not Implemented!")
	case .ULM:
		log.panic("Not Implemented!")
	case .Count:

	}
	return
}
