package ornot_zbp

import "base:intrinsics"
import "core:log"
import "core:math"
import "core:mem"
import "core:slice"

Header :: struct {
	ptr: union #shared_nil {
		^HeaderV1,
		^HeaderV2,
		^HeaderV3,
		^HeaderV4,
	},
	len: u64,
}
transmit_mode_to_standard_encoding: [4]TransmitReceiveOrientation = {
	{transmit = .Rows, receive = .Rows},
	{transmit = .Rows, receive = .Columns},
	{transmit = .Columns, receive = .Rows},
	{transmit = .Columns, receive = .Columns},
}

get_header :: proc(headerBytes: []byte) -> (header: Header, ok: bool) {
	baseHeader := cast(^BaseHeader)raw_data(headerBytes)
	if baseHeader.magic != HeaderMagic {
		log.errorf("Byte Magic 0x%X does not match ZBP Magic %X!", baseHeader.magic, HeaderMagic)
		return
	}
	switch baseHeader.major {
	case 1:
		header = {cast(^HeaderV1)raw_data(headerBytes[:size_of(HeaderV1)]), auto_cast len(headerBytes)}
	case 2:
		header = {cast(^HeaderV2)raw_data(headerBytes[:size_of(HeaderV2)]), auto_cast len(headerBytes)}
	case 3:
		header = {cast(^HeaderV3)raw_data(headerBytes[:size_of(HeaderV3)]), auto_cast len(headerBytes)}
	case 4:
		header = {cast(^HeaderV4)raw_data(headerBytes[:size_of(HeaderV4)]), auto_cast len(headerBytes)}
	case:
		log.errorf("Unsupported Major Version Number %d", baseHeader.major)
		ok = false
	}
	ok = true
	return
}

get_header_backing :: proc(header: Header) -> (bytes: []byte) {
	#no_type_assert ptr := header.ptr.(^HeaderV1)
	bytes = slice.bytes_from_ptr(ptr, auto_cast header.len)
	return
}

// Each receive event is stored as one allocation per receive, which depends on the contrast mode.
allocations_per_receive :: proc(header: Header) -> (count: u32, ok := true) {
	contrast_mode: ContrastMode; contrast_data_flags: ContrastDataFlags
	switch h in header.ptr {
	case ^HeaderV1:
	case ^HeaderV2:
		contrast_mode = h.contrast_mode
	case ^HeaderV3:
		contrast_mode = h.contrast_mode
		contrast_data_flags = transmute(ContrastDataFlags)cast(u8)h.contrast_data_flags
	case ^HeaderV4:
		contrast_mode = h.contrast_mode
		contrast_data_flags = transmute(ContrastDataFlags)cast(u8)h.contrast_data_flags
	}
	if contrast_mode == .None || ContrastDataFlagsKind.Reduced in contrast_data_flags {
		count = 1
		return
	}
	#partial switch contrast_mode {
	case .A1S2:
		count = 3
	case .A2:
		count = 2
	case:
		log.errorf("Unsupported contrast mode for allocation count: %v!", contrast_mode)
		ok = false
	}
	return
}

bytes_per_sample :: proc(kind: DataKind) -> (size: u32, ok := true) {
	switch kind {
	case .Int16, .Float16:
		size = 2
	case .Int16Complex, .Float16Complex:
		size = 4
	case .Float32:
		size = 4
	case .Float32Complex:
		size = 8
	case:
		log.errorf("Invalid data kind %v", kind)
		ok = false
	}
	return
}

get_element_count :: proc(header: Header) -> (element_count: [2]u16, ok := true) {
	receive_event_count, channel_count, data_frame_count: u32
	acquisition_kind: AcquisitionKind
	switch h in header.ptr {
	case ^HeaderV1:
		transmit_mode := transmit_mode_to_standard_encoding[h.transmit_mode]
		if transmit_mode.receive == .Rows do element_count = {auto_cast h.channel_count, 0}
		else if transmit_mode.receive == .Columns do element_count = {0, auto_cast h.channel_count}
		return
	case ^HeaderV2:
		acquisition_kind = h.acquisition_mode
		receive_event_count = h.receive_event_count
		channel_count = h.channel_count
		data_frame_count = h.raw_data_dimension.z
		break
	case ^HeaderV3:
		acquisition_kind = h.acquisition_mode
		receive_event_count = h.receive_event_count
		channel_count = h.channel_count
		data_frame_count = h.raw_data_dimension.z
		break
	case ^HeaderV4:
		element_count = auto_cast h.element_count
		return
	}

	max_element_count: [RCAOrientation]u32
	outerLoop: for i in 0 ..< data_frame_count {
		switch acquisition_kind {
		case .FORCES:
			acq_param := get_acquisition_parameter(header, FORCESParameters, i) or_return
			orientation := cast(TransmitReceiveOrientation)acq_param.transmit_focus.transmit_receive_orientation
			if orientation.receive == .None do continue
			max_element_count[orientation.receive] = channel_count
			if max_element_count[.Rows] != 0 && max_element_count[.Columns] != 0 do break outerLoop
		case .UFORCES:
			acq_param := get_acquisition_parameter(header, uFORCESParameters, i) or_return
			orientation := cast(TransmitReceiveOrientation)acq_param.transmit_focus.transmit_receive_orientation
			if orientation.receive == .None do continue
			max_element_count[orientation.receive] = channel_count
			if max_element_count[.Rows] != 0 && max_element_count[.Columns] != 0 do break outerLoop
		case .HERCULES:
			acq_param := get_acquisition_parameter(header, HERCULESParameters, i) or_return
			orientation := cast(TransmitReceiveOrientation)acq_param.transmit_focus.transmit_receive_orientation
			if orientation.receive == .None do continue
			max_element_count[orientation.receive] = channel_count
			if max_element_count[.Rows] != 0 && max_element_count[.Columns] != 0 do break outerLoop
		case .RCA_VLS:
			acq_param := get_acquisition_parameter(header, VLSParameters, i) or_return
			orientations_offset := acq_param.transmit_receive_orientations_offset
			orientations := get_header_offset_slice(header, []TransmitReceiveOrientation, orientations_offset, receive_event_count) or_return
			for orientation in orientations {
				if orientation.receive == .None do continue
				max_element_count[orientation.receive] = channel_count
				if max_element_count[.Rows] != 0 && max_element_count[.Columns] != 0 do break outerLoop
			}
		case .RCA_TPW:
			acq_param := get_acquisition_parameter(header, TPWParameters, i) or_return
			orientations_offset := acq_param.transmit_receive_orientations_offset
			orientations := get_header_offset_slice(header, []TransmitReceiveOrientation, orientations_offset, receive_event_count) or_return
			for orientation in orientations {
				if orientation.receive == .None do continue
				max_element_count[orientation.receive] = channel_count
				if max_element_count[.Rows] != 0 && max_element_count[.Columns] != 0 do break outerLoop
			}
		case .UHERCULES:
			acq_param := get_acquisition_parameter(header, uHERCULESParameters, i) or_return
			orientation := cast(TransmitReceiveOrientation)acq_param.transmit_focus.transmit_receive_orientation
			if orientation.receive == .None do continue
			max_element_count[orientation.receive] = channel_count
			if max_element_count[.Rows] != 0 && max_element_count[.Columns] != 0 do break outerLoop
		case .RACES:
			log.error("Not Implemented!")
			ok = false
		case .EPIC_FORCES:
			acq_param := get_acquisition_parameter(header, EPIC_FORCESParameters, i) or_return
			foci_offset := acq_param.transmit_foci_offset
			foci := get_header_offset_slice(header, []RCATransmitFocus, foci_offset, receive_event_count) or_return
			for focus in foci {
				orientation := cast(TransmitReceiveOrientation)focus.transmit_receive_orientation
				if orientation.receive == .None do continue
				max_element_count[orientation.receive] = channel_count
				if max_element_count[.Rows] != 0 && max_element_count[.Columns] != 0 do break outerLoop
			}
		case .EPIC_UFORCES:
			log.error("Not Implemented!")
			ok = false
		case .EPIC_UHERCULES:
			log.error("Not Implemented!")
			ok = false
		case .Flash:
			log.error("Not Implemented!")
			ok = false
		case .HERO_PA:
			acq_param := get_acquisition_parameter(header, HERO_PAParameters, i) or_return
			orientation := cast(TransmitReceiveOrientation)acq_param.transmit_receive_orientation
			if orientation.receive == .None do continue
			max_element_count[orientation.receive] = channel_count
			if max_element_count[.Rows] != 0 && max_element_count[.Columns] != 0 do break outerLoop
		case .HEXDoppler:
			max_element_count[.Rows] = channel_count
			max_element_count[.Columns] = channel_count
			break outerLoop
		case .XDoppler:
			max_element_count[.Rows] = channel_count
			max_element_count[.Columns] = channel_count
			break outerLoop
		}
	}

	element_count[0], element_count[1] = auto_cast max_element_count[.Rows], auto_cast max_element_count[.Columns]
	if element_count[0] == 0 do element_count[0], element_count[1] = element_count[1], element_count[0]

	return
}

get_time_delay :: proc(header: Header, #any_int data_frame_index: u32) -> (time_delay: f32, ok := true) {
	switch h in header.ptr {
	case ^HeaderV1:
		time_delay = h.time_offset
	case ^HeaderV2:
		time_delay = h.time_offset
		// As per the issue in version 2.1. See docs/ZBP.md
		if h.minor == 1 && h.emission_descriptors_offset >= 0 {
			emission_descriptor :=
				(get_header_offset(header, []EmissionDescriptor, h.emission_descriptors_offset, h.raw_data_dimension.z) or_return)[data_frame_index]
			switch emission_descriptor.emission_kind {
			case .Sine:
				parameters := get_header_offset(header, EmissionSineParameters, emission_descriptor.parameters_offset) or_return
				time_delay += 0.5 * parameters.cycles / parameters.frequency
			case .Chirp:
				parameters := get_header_offset(header, EmissionChirpParameters, emission_descriptor.parameters_offset) or_return
				time_delay += 0.5 * parameters.duration
			}
		}
	case ^HeaderV3:
		time_delay = (get_header_offset(header, []f32, h.time_delays_offset, h.raw_data_dimension.z) or_return)[data_frame_index]
	case ^HeaderV4:
		time_delay = (get_header_offset(header, []f32, h.time_delays_offset, h.data_frame_count) or_return)[data_frame_index]
	}
	return
}

get_emission_parameter :: proc(header: Header, #any_int data_frame_index: u32) -> (parameter: union {
		EmissionSineParameters,
		EmissionChirpParameters,
	}, ok := true) {
	emission_descriptors_offset: i32
	data_frame_count: u32
	switch h in header.ptr {
	case ^HeaderV1:
		parameter = EmissionSineParameters {
			cycles    = 2,
			frequency = h.demodulation_frequency,
		}
		return
	case ^HeaderV2:
		emission_descriptors_offset = h.emission_descriptors_offset
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV3:
		emission_descriptors_offset = h.emission_descriptors_offset
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV4:
		emission_descriptors_offset = h.emission_descriptors_offset
		data_frame_count = h.data_frame_count
	}
	if emission_descriptors_offset >= 0 {
		emission_descriptor := (get_header_offset(header, []EmissionDescriptor, emission_descriptors_offset, data_frame_count) or_return)[data_frame_index]
		switch emission_descriptor.emission_kind {
		case .Sine:
			parameter = get_header_offset(header, EmissionSineParameters, emission_descriptor.parameters_offset) or_return
		case .Chirp:
			parameter = get_header_offset(header, EmissionChirpParameters, emission_descriptor.parameters_offset) or_return
		}
	}
	return
}

// NOTE(DD): Temporary allocator will be used if header is V1
get_acquisition_parameter :: proc(header: Header, $T: typeid, #any_int data_frame_index: u32) -> (parameter: ^T, ok := true) {
	orientationTypes :: bit_set[AcquisitionKind;u32]{.FORCES, .UFORCES, .HERCULES, .UHERCULES}
	acquisition_kind: AcquisitionKind
	parameters_offset: i32
	receive_event_count, data_frame_count: u32
	switch h in header.ptr {
	case ^HeaderV1:
		when T == FORCESParameters {
			parameter = new(FORCESParameters)
			parameter^ = FORCESParameters {
				transmit_focus = {focal_depth = h.focal_depths[0], steering_angle = h.steering_angles[0], transmit_receive_orientation = h.transmit_mode},
			}
		} else when T == uFORCESParameters {
			parameter = new(uFORCESParameters)
			parameter^ = uFORCESParameters {
				transmit_focus = {focal_depth = h.focal_depths[0], steering_angle = h.steering_angles[0], transmit_receive_orientation = h.transmit_mode},
				sparse_elements_offset = auto_cast offset_of(HeaderV1, sparse_elements),
			}
		} else when T == HERCULESParameters {
			parameter = new(HERCULESParameters)
			parameter^ = HERCULESParameters {
				transmit_focus = {focal_depth = h.focal_depths[0], steering_angle = h.steering_angles[0], transmit_receive_orientation = h.transmit_mode},
			}
		} else when T == uHERCULESParameters {
			parameter = new(uHERCULESParameters)
			parameter^ = uHERCULESParameters {
				transmit_focus = {focal_depth = h.focal_depths[0], steering_angle = h.steering_angles[0], transmit_receive_orientation = h.transmit_mode},
				sparse_elements_offset = auto_cast offset_of(HeaderV1, sparse_elements),
			}
		} else {
			ok = false
		}
		return
	case ^HeaderV2:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV3:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV4:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.data_frame_count
	}

	parameter = &(get_header_offset(header, []T, parameters_offset, data_frame_count) or_return)[data_frame_index]
	return
}

get_transmit_foci :: proc(header: Header, data_frame_index: u32) -> (transmitFoci: []RCATransmitFocus, ok := true) {
	orientationTypes :: bit_set[AcquisitionKind;u32]{.EPIC_FORCES, .EPIC_UFORCES, .RACES, .EPIC_UHERCULES}
	acquisition_kind: AcquisitionKind
	parameters_offset: i32
	receive_event_count, data_frame_count: u32
	switch h in header.ptr {
	case ^HeaderV1:
		return
	case ^HeaderV2:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV3:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV4:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.data_frame_count
	}

	transmit_foci_offset: i32 = -1
	#partial switch acquisition_kind {
	case .EPIC_FORCES:
		parameter := (get_header_offset(header, []EPIC_FORCESParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		transmit_foci_offset = parameter.transmit_foci_offset
	case .EPIC_UFORCES:
		fallthrough
	case .RACES:
		fallthrough
	case .EPIC_UHERCULES:
		log.error("Not Implemented!")
		ok = false
	}
	if transmit_foci_offset >= 0 {
		transmitFoci = get_header_offset(header, []RCATransmitFocus, transmit_foci_offset, receive_event_count) or_return
	}
	return
}

// NOTE(DD): May use the temporary allocator for HeaderV1 datasets
get_transmit_receive_orientations :: proc(header: Header, data_frame_index: u32) -> (elements: []TransmitReceiveOrientation, ok := true) {
	orientationTypes :: bit_set[AcquisitionKind;u32]{.RCA_VLS, .RCA_TPW}
	acquisition_kind: AcquisitionKind
	parameters_offset: i32
	receive_event_count, data_frame_count: u32
	switch h in header.ptr {
	case ^HeaderV1:
		if AcquisitionKind(h.beamform_mode) in orientationTypes {
			elements = make([]TransmitReceiveOrientation, h.receive_event_count, context.temp_allocator)
			slice.fill(elements, auto_cast h.transmit_mode)
		}
		return
	case ^HeaderV2:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV3:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV4:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.data_frame_count
	}

	orientations_offset: i32 = -1
	#partial switch acquisition_kind {
	case .RCA_VLS:
		parameter := (get_header_offset(header, []VLSParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		orientations_offset = parameter.transmit_receive_orientations_offset
	case .RCA_TPW:
		parameter := (get_header_offset(header, []TPWParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		orientations_offset = parameter.transmit_receive_orientations_offset
	}
	if orientations_offset >= 0 {
		elements = get_header_offset(header, []TransmitReceiveOrientation, orientations_offset, receive_event_count) or_return
	}
	return
}

get_focus_depths :: proc(header: Header, data_frame_index: u32) -> (elements: []f32, ok := true) {
	focalTypes :: bit_set[AcquisitionKind;u32]{.RCA_VLS}
	acquisition_kind: AcquisitionKind
	parameters_offset: i32
	receive_event_count, data_frame_count: u32
	switch h in header.ptr {
	case ^HeaderV1:
		if AcquisitionKind(h.beamform_mode) in focalTypes {
			elements = h.focal_depths[:(h.receive_event_count)]
		}
		return
	case ^HeaderV2:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV3:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV4:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.data_frame_count
	}

	focal_depths_offset: i32 = -1
	#partial switch acquisition_kind {
	case .RCA_TPW:
		parameter := (get_header_offset(header, []TPWParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		focal_depths_offset = parameter.tilting_angles_offset
	}
	if focal_depths_offset >= 0 {
		elements = get_header_offset(header, []f32, focal_depths_offset, receive_event_count) or_return
	}
	return
}

// NOTE(DD): May use the temporary allocator for HeaderV1 datasets
get_origin_offsets :: proc(header: Header, data_frame_index: u32) -> (elements: []f32, ok := true) {
	focalTypes :: bit_set[AcquisitionKind;u32]{.RCA_VLS}
	acquisition_kind: AcquisitionKind
	parameters_offset: i32
	receive_event_count, data_frame_count: u32
	switch h in header.ptr {
	case ^HeaderV1:
		if AcquisitionKind(h.beamform_mode) in focalTypes {
			elements = make([]f32, h.receive_event_count, context.temp_allocator)
			copy(elements, h.focal_depths[:])
			for &element, index in elements {
				element *= math.cos(math.to_radians(h.steering_angles[index]))
			}
			elements = h.steering_angles[:(h.receive_event_count)]
		}
		return
	case ^HeaderV2:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV3:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV4:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.data_frame_count
	}

	steering_angles_offset: i32 = -1
	#partial switch acquisition_kind {
	case .RCA_TPW:
		parameter := (get_header_offset(header, []TPWParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		steering_angles_offset = parameter.tilting_angles_offset
	case .RCA_VLS:
		parameter := (get_header_offset(header, []XDopplerParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		steering_angles_offset = parameter.tilting_angles_offset
	}
	if steering_angles_offset >= 0 {
		elements = get_header_offset(header, []f32, steering_angles_offset, receive_event_count) or_return
	}
	return
}

get_tilting_angles :: proc(header: Header, data_frame_index: u32) -> (elements: []f32, ok := true) {
	focalTypes :: bit_set[AcquisitionKind;u32]{.RCA_TPW, .XDoppler}
	acquisition_kind: AcquisitionKind
	parameters_offset: i32
	receive_event_count, data_frame_count: u32
	switch h in header.ptr {
	case ^HeaderV1:
		if AcquisitionKind(h.beamform_mode) in focalTypes {
			elements = h.steering_angles[:(h.receive_event_count)]
		}
		return
	case ^HeaderV2:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV3:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV4:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.data_frame_count
	}

	steering_angles_offset: i32 = -1
	#partial switch acquisition_kind {
	case .RCA_TPW:
		parameter := (get_header_offset(header, []TPWParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		steering_angles_offset = parameter.tilting_angles_offset
	case .RCA_VLS:
		parameter := (get_header_offset(header, []XDopplerParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		steering_angles_offset = parameter.tilting_angles_offset
	}
	if steering_angles_offset >= 0 {
		elements = get_header_offset(header, []f32, steering_angles_offset, receive_event_count) or_return
	}
	return
}

get_sparse_elements :: proc(header: Header, data_frame_index: u32) -> (elements: []i16, ok := true) {
	sparseTypes :: bit_set[AcquisitionKind;u32]{.UFORCES, .UHERCULES}
	acquisition_kind: AcquisitionKind
	parameters_offset: i32
	receive_event_count, data_frame_count: u32
	switch h in header.ptr {
	case ^HeaderV1:
		if AcquisitionKind(h.beamform_mode) in sparseTypes {
			elements = h.sparse_elements[:h.receive_event_count - 1]
		}
		return
	case ^HeaderV2:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV3:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.raw_data_dimension.z
	case ^HeaderV4:
		acquisition_kind = h.acquisition_mode
		parameters_offset = h.acquisition_parameters_offset
		receive_event_count = h.receive_event_count
		data_frame_count = h.data_frame_count
	}

	sparse_elements_offset: i32 = -1
	#partial switch acquisition_kind {
	case .UFORCES:
		parameter := (get_header_offset(header, []uFORCESParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		sparse_elements_offset = parameter.sparse_elements_offset
	case .UHERCULES:
		parameter := (get_header_offset(header, []uHERCULESParameters, parameters_offset, data_frame_count) or_return)[data_frame_index]
		sparse_elements_offset = parameter.sparse_elements_offset
	}
	if sparse_elements_offset >= 0 {
		elements = get_header_offset(header, []i16, sparse_elements_offset, receive_event_count - 1) or_return
	}
	return
}

get_channel_mapping :: proc(header: Header) -> (mapping: []i16, ok := true) {
	switch h in header.ptr {
	case ^HeaderV1:
		mapping = h.channel_mapping[:h.channel_count]
	case ^HeaderV2:
		mapping = get_header_offset(header, []i16, h.channel_mapping_offset, h.channel_count) or_return
	case ^HeaderV3:
		mapping = get_header_offset(header, []i16, h.channel_mapping_offset, h.channel_count) or_return
	case ^HeaderV4:
		if h.data_layout_kind == .VsxPageSet && h.data_layout_offset >= 0 {
			layout := get_header_offset(header, ^VsxPageSetDataLayoutParameters, h.data_layout_offset) or_return
			if layout.channel_mapping_offset >= 0 {
				mapping_count := h.element_count[0] + h.element_count[1]
				mapping = get_header_offset(header, []i16, layout.channel_mapping_offset, mapping_count) or_return
			}
		}
	}
	return
}

set_channel_mapping :: proc(header: ^Header, mapping: []i16, allocator := context.allocator) -> (ok: bool) {
	channel_count: u32
	switch h in header.ptr {
	case ^HeaderV1:
		channel_count = h.channel_count
	case ^HeaderV2:
		channel_count = h.channel_count
	case ^HeaderV3:
		channel_count = h.channel_count
	case ^HeaderV4:
		if len(mapping) == 0 {
			if h.data_layout_kind == .VsxPageSet && h.data_layout_offset >= 0 {
				layout := get_header_offset(header^, ^VsxPageSetDataLayoutParameters, h.data_layout_offset) or_return
				layout.channel_mapping_offset = -1
			}
			return true
		}
		if h.data_layout_kind != .VsxPageSet || h.data_layout_offset < 0 {
			log.error("Version 4 channel mappings require VSX page-set layout parameters!")
			return
		}
		mapping_count := h.element_count[0] + h.element_count[1]
		if len(mapping) != int(mapping_count) {
			log.errorf("VSX page-set mapping must contain all %d array channels; got %d!", mapping_count, len(mapping))
			return
		}
		layout_offset := h.data_layout_offset
		layout := get_header_offset(header^, ^VsxPageSetDataLayoutParameters, layout_offset) or_return
		if layout.channel_mapping_offset >= 0 {
			if header_mapping, header_mapping_ok := get_header_offset(header^, []i16, layout.channel_mapping_offset, auto_cast mapping_count);
			   header_mapping_ok {
				copy(header_mapping, mapping)
				return true
			}
		}
		offset := set_header_offset(header, mapping, allocator) or_return
		layout = get_header_offset(header^, ^VsxPageSetDataLayoutParameters, layout_offset) or_return
		layout.channel_mapping_offset = offset
		return true
	}

	if channel_count != auto_cast len(mapping) {
		log.errorf("Channel count %d does not equal mapping length %d!", channel_count, len(mapping))
		return
	}

	#partial switch h in header.ptr {
	case ^HeaderV1:
		copy(h.channel_mapping[:h.channel_count], mapping)
	case ^HeaderV2:
		if header_mapping, header_mapping_ok := get_header_offset(header^, []i16, h.channel_mapping_offset, auto_cast h.channel_count); header_mapping_ok {
			copy(header_mapping, mapping)
		} else {
			offset := set_header_offset(header, mapping, allocator) or_return
			header.ptr.(^HeaderV2).channel_mapping_offset = offset
		}
	case ^HeaderV3:
		if header_mapping, header_mapping_ok := get_header_offset(header^, []i16, h.channel_mapping_offset, auto_cast h.channel_count); header_mapping_ok {
			copy(header_mapping, mapping)
		} else {
			offset := set_header_offset(header, mapping, allocator) or_return
			header.ptr.(^HeaderV3).channel_mapping_offset = offset
		}
	}
	return
}

get_header_offset :: proc {
	get_header_offset_value,
	get_header_offset_ptr,
	get_header_offset_multiptr,
	get_header_offset_slice,
}

get_header_offset_value :: #force_inline proc(
	header: Header,
	$T: typeid,
	#any_int offset: i32,
) -> (
	value: T,
	ok := true,
) where !intrinsics.type_is_slice(T) &&
	!intrinsics.type_is_pointer(T) {
	value = (get_header_offset(header, ^T, offset) or_return)^
	return
}

get_header_offset_ptr :: #force_inline proc(header: Header, $T: typeid/^$E, #any_int offset: i32) -> (value: T, ok: bool) {
	if offset >= 0 {
		if u64(offset) + size_of(E) > header.len {
			return
		}
		#no_bounds_check value = cast(^E)raw_data(get_header_backing(header)[offset:][:size_of(E)])
	}
	ok = true
	return
}

get_header_offset_multiptr :: #force_inline proc(header: Header, $T: typeid/[^]$E, #any_int offset: i32) -> (value: T, ok: bool) {
	if offset >= 0 {
		if u64(offset) + size_of(E) > header.len {
			return
		}
		#no_bounds_check value = cast([^]E)raw_data(get_header_backing(header)[offset:][:size_of(E)])
	}
	ok = true
	return
}

get_header_offset_slice :: #force_inline proc(header: Header, $T: typeid/[]$E, #any_int offset: i32, #any_int length: u64) -> (value: T, ok: bool) {
	if offset >= 0 {
		if u64(offset) + u64(length) * size_of(E) > header.len {
			return
		}
		#no_bounds_check value = slice.reinterpret([]E, get_header_backing(header)[offset:][:length * size_of(E)])
	}
	ok = true
	return
}

set_header_offset :: proc {
	set_header_offset_value,
	set_header_offset_ptr,
	set_header_offset_slice,
}

set_header_offset_value :: proc(
	header: ^Header,
	value: $T,
	allocator := context.allocator,
	loc := #caller_location,
) -> (
	offset: i32,
	ok: bool,
) where !intrinsics.type_is_slice(T) &&
	!intrinsics.type_is_pointer(T) {
	#no_type_assert ptr := cast(^rawptr)&(header.ptr.(^HeaderV1))
	value_offset := mem.align_forward_int(cast(int)header.len, OffsetAlignment)
	alloc_error: mem.Allocator_Error
	ptr^, alloc_error = mem.resize(ptr^, auto_cast header.len, value_offset + size_of(T), max(mem.DEFAULT_ALIGNMENT, OffsetAlignment), allocator, loc)
	if alloc_error != nil {
		log.errorf("Allocation failed: %s!", alloc_error)
		return
	}
	(cast(^T)(cast(uintptr)(ptr^) + uintptr(value_offset)))^ = value
	header.len = auto_cast (value_offset + size_of(T))
	ok = true
	return
}

set_header_offset_ptr :: proc(header: ^Header, value: $T/^$E, allocator := context.allocator, loc := #caller_location) -> (offset: i32, ok: bool) {
	return set_header_offset_value(header, value^, allocator, loc)
}

set_header_offset_slice :: proc(header: ^Header, value: $T/[]$E, allocator := context.allocator, loc := #caller_location) -> (offset: i32, ok: bool) {
	#no_type_assert ptr := cast(^rawptr)&(header.ptr.(^HeaderV1))
	value_offset := mem.align_forward_int(cast(int)header.len, OffsetAlignment)
	alloc_error: mem.Allocator_Error
	ptr^, alloc_error = mem.resize(ptr^, auto_cast header.len, value_offset + slice.size(value), max(mem.DEFAULT_ALIGNMENT, OffsetAlignment), allocator, loc)
	if alloc_error != nil {
		log.errorf("Allocation failed: %s!", alloc_error)
		return
	}
	copy(slice.from_ptr(cast([^]E)(cast(uintptr)(ptr^) + uintptr(value_offset)), len(value)), value)
	header.len = auto_cast (value_offset + slice.size(value))
	ok = true
	return
}
