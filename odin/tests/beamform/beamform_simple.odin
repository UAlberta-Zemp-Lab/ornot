package ornot_test_beamform

import "core:fmt"
import "core:log"
import "core:os"
import "core:strings"
import "ornot:beamform"
import ogl "ornot:beamform/ogl_beamformer"
import "ornot:zbp"
import zstd "ornot:zstd"

main :: proc() {
	context.logger = log.create_console_logger()

	// Get Filename
	filename: string
	if len(os.args) > 1 do filename = os.args[1]
	if len(filename) == 0 {
		fmt.printfln("Enter the path (relative) to the *.bp file: ")

		// TODO(DD): Do this properly
		buf: [256]byte
		n, read_err := os.read(os.stdin, buf[:])
		if read_err != nil {
			log.panicf("Error Reading Input: %s", read_err)
		}
		filename = string(buf[:n])
		filename = strings.trim_right(filename, "\r\n")
	}
	if len(filename) == 0 do log.panicf("Filename is empty!")

	// Load BpFile
	file, file_open_err := os.open(filename, {.Read})
	if file_open_err != nil do log.panicf("Could not open file %s: %s", filename, file_open_err)
	defer os.close(file)

	file_bytes, file_read_err := os.read_entire_file(file, context.allocator)
	if file_read_err != nil do log.panicf("Could not read file %s: %s", filename, file_read_err)
	defer delete(file_bytes)

	header, header_ok := zbp.get_header(file_bytes)
	if !header_ok do log.panic("Failed to load ZBP header!")

	// Get Raw Data
	raw_data_slice: []byte
	raw_compression: zbp.DataCompressionKind
	switch h in header.ptr {
	case ^zbp.HeaderV1:
	case ^zbp.HeaderV2:
		if h.raw_data_offset >= 0 {
			raw_data_slice, _ = zbp.get_header_offset_slice(header, []byte, h.raw_data_offset, header.len - auto_cast h.raw_data_offset)
			raw_compression = h.raw_data_compression_kind
		}
	case ^zbp.HeaderV3:
		if h.raw_data_offset >= 0 {
			raw_data_slice, _ = zbp.get_header_offset_slice(header, []byte, h.raw_data_offset, h.raw_data_size)
			raw_compression = h.raw_data_compression_kind
		}
	case ^zbp.HeaderV4:
		log.panic("Not Implemented!")
	}

	if len(raw_data_slice) == 0 {
		log.panic("Not Implemented!")
	}

	// Decompress Data
	decompressed_data: []byte
	defer delete(decompressed_data)
	switch raw_compression {
	case .None:
	case .ZSTD:
		content_size := zstd.getFrameContentSize(raw_data(raw_data_slice), uint(len(raw_data_slice)))
		if content_size == transmute(u64)i64(zstd.CONTENTSIZE_UNKNOWN) || content_size == transmute(u64)i64(zstd.CONTENTSIZE_ERROR) {
			log.panicf("Could not get ZSTD frame content size: %d", content_size)
		}

		decompressed_data = make([]byte, content_size)
		written := zstd.decompress(raw_data(decompressed_data), uint(len(decompressed_data)), raw_data(raw_data_slice), uint(len(raw_data_slice)))
		if zstd.isError(written) != 0 do log.panicf("ZSTD decompression failed: %s", zstd.getErrorName(written))
		if written != uint(content_size) do log.panicf("ZSTD decompressed %d bytes, expected %d", written, content_size)

		raw_data_slice = decompressed_data[:written]
	}

	data_descriptor := beamform.create_data_descriptor(header)

	parameter_set, parameter_set_ok := beamform.create_parameter_set(header, 0)
	if !parameter_set_ok do log.panic("Failed to create parameter set!")

	parameter_set.output_points = {1024, 1024, 1, 1}
	parameter_set.reconstruction_flags = {.Demodulate, .DAS, .CoherencyWeighting}
	parameter_set.decimation_rate = 1
	parameter_set.f_number = 1
	parameter_set.interpolation_mode = .Cubic
	parameter_set.readi_group_count = 0

	// TODO(DD): Do this better
	push_parameters: ogl.PushParameters
	push_parameters.voxel_transform = transmute([16]f32)beamform.create_xz_plane_transform({-50e-3, 50e-3}, {20e-3, 100e-3}, 0e-3)
	push_parameters.focus_depth = 50e-3
	push_parameters.steering_angle = 0
	push_parameters.origin_offset = 0e-3
	push_parameters.transmit_receive_orientation = cast(u16)transmute(u8)(zbp.TransmitReceiveOrientation{transmit = .Rows, receive = .Columns})

	result: u32
	// result = ogl.maximum_rf_data_size()
	result = ogl.push_parameter_register(&parameter_set, 0)
	if !check_ogl_result(result) do return

	result = ogl.push_data_with_compute(raw_data(raw_data_slice), &data_descriptor, &push_parameters, 0)
	if !check_ogl_result(result) do return
}

check_ogl_result :: proc(result: u32) -> (ok := true) {
	if result == 0 {
		error_kind := ogl.get_last_error()
		error_string := ogl.get_last_error_string()
		log.errorf("Ogl Beamformer Error: %s: %s", error_string, error_kind)
		ok = false
	}
	return
}
