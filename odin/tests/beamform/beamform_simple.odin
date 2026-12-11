package ornot_test_beamform

import "core:fmt"
import "core:log"
import "core:os"
import "core:strings"
import "ornot:beamform"
import "ornot:zbp"

main :: proc() {
	context.logger = log.create_console_logger()

	log.info("Start!")

	beamform.load_ogl_beamformer_lib()
	if !beamform.ogl_lib_loaded do log.panic("Could not load ogl_beamformer_lib!")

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
	raw_data: []byte
	raw_compression: zbp.DataCompressionKind
	switch h in header.ptr {
	case ^zbp.HeaderV1:
	case ^zbp.HeaderV2:
		if h.raw_data_offset >= 0 {
			raw_data, _ = zbp.get_header_offset_slice(header, []byte, h.raw_data_offset, header.len - auto_cast h.raw_data_offset)
			raw_compression = h.raw_data_compression_kind
		}
	case ^zbp.HeaderV3:
		if h.raw_data_offset >= 0 {
			raw_data, _ = zbp.get_header_offset_slice(header, []byte, h.raw_data_offset, h.raw_data_size)
			raw_compression = h.raw_data_compression_kind
		}
	case ^zbp.HeaderV4:
		log.panic("Not Implemented!")
	}

	if len(raw_data) == 0 {
		log.panic("Not Implemented!")
	}

	// Decompress Data
	switch raw_compression {
	case .None:
	case .ZSTD:
		log.panic("Not Implemented!")
	}

	parameter_set, parameter_set_ok := beamform.create_parameter_set(header, 0)
	if !parameter_set_ok do log.panic("Failed to create parameter set!")

	parameter_set.output_points = {128, 128, 1, 1}
	parameter_set.reconstruction_flags = {.Demodulate, .DAS, .CoherencyWeighting}
	parameter_set.decimation_rate = 1
	parameter_set.f_number = 1
	parameter_set.interpolation_mode = .Cubic
	parameter_set.readi_group_count = 0

	log.info("Load Success!")
}
