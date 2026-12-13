/* See LICENSE for license details. */

// GENERATED CODE
package ornot_ogl_beamformer

when ODIN_OS == .Windows {
    foreign import lib {
        "../../../submodules/ogl_beamforming/out/ogl_beamformer_lib_static.lib",
        "system:Synchronization.lib",
    }
}
when ODIN_OS == .Linux || ODIN_OS == .Darwin {
    foreign import lib "../../../submodules/ogl_beamforming/out/ogl_beamformer_lib_static.a"
}


// NOTE: Constants (Integer)
BeamformerChunkChannelCount        :: (16)
BeamformerMaxComputeShaderStages   :: (16)
BeamformerMaxBacklogFrames         :: (4096)
BeamformerFrameAlignment           :: (64)
BeamformerMaxRawDataFramesInFlight :: (3)
BeamformerMaxAcquisitionCount      :: (65535)
BeamformerParameterRegistersCount  :: (256)

DecodeMode :: enum i32 {
	None     = 0,
	Hadamard = 1,
	Count    = 2,
}

RCAOrientation :: enum i32 {
	None    = 0,
	Rows    = 1,
	Columns = 2,
	Count   = 3,
}

SamplingMode :: enum i32 {
	_2X   = 0,
	_4X   = 1,
	Count = 2,
}

DataKind :: enum i32 {
	Int16          = 0,
	Int16Complex   = 1,
	Float32        = 2,
	Float32Complex = 3,
	Float16        = 4,
	Float16Complex = 5,
	Count          = 6,
}

RFDimension :: enum i32 {
	Channels = 0,
	Events   = 1,
	Samples  = 2,
	Count    = 3,
}

DataLayout :: enum i32 {
	ChannelEventSample = 0,
	ChannelSampleEvent = 1,
	EventChannelSample = 2,
	SampleChannelEvent = 3,
	RawBuffer          = 4,
	Image              = 5,
	Count              = 6,
}

ContrastMode :: enum i32 {
	None  = 0,
	A1S2  = 1,
	Count = 2,
}

EmissionKind :: enum i32 {
	Sine  = 0,
	Chirp = 1,
	Count = 2,
}

InterpolationMode :: enum i32 {
	Nearest = 0,
	Linear  = 1,
	Cubic   = 2,
	Count   = 3,
}

ViewPlaneTag :: enum i32 {
	XZ        = 0,
	YZ        = 1,
	XY        = 2,
	Arbitrary = 3,
	Count     = 4,
}

AcquisitionKind :: enum i32 {
	FORCES         = 0,
	UFORCES        = 1,
	HERCULES       = 2,
	RCA_VLS        = 3,
	RCA_TPW        = 4,
	UHERCULES      = 5,
	RACES          = 6,
	EPIC_FORCES    = 7,
	EPIC_UFORCES   = 8,
	EPIC_UHERCULES = 9,
	Flash          = 10,
	HERO_PA        = 11,
	ULM            = 12,
	Count          = 13,
}

FilterKind :: enum i32 {
	None         = 0,
	Generic      = 1,
	Kaiser       = 2,
	MatchedChirp = 3,
	Count        = 4,
}

LiveFeedbackFlags :: enum i32 {
	ImagePlaneOffsets = 0,
	TransmitPower     = 1,
	TGCControlPoints  = 2,
	SaveData          = 3,
	SaveNameTag       = 4,
	StopImaging       = 5,
	AcquisitionKind   = 6,
	Count             = 7,
}

ShaderKind :: enum i32 {
	Decode     = 0,
	Filter     = 1,
	Demodulate = 2,
	DAS        = 3,
	Hilbert    = 4,
	Count      = 5,
}

BeamformerShaderKind_ComputeCount :: (5)

ReconstructionFlag :: enum i32 {
	Demodulate         = 0,
	DAS                = 1,
	CoherencyWeighting = 2,
}

ReconstructionFlags :: bit_set[ReconstructionFlag; i32]

SineParameters :: struct {
	cycles:    f32,
	frequency: f32,
}

ChirpParameters :: struct {
	duration:      f32,
	min_frequency: f32,
	max_frequency: f32,
}

EmissionParameters :: struct {
	kind: EmissionKind,

	using _: struct #raw_union {
		sine:  SineParameters,
		chirp: ChirpParameters,
	},
}

KaiserFilterParameters :: struct {
	length:           u32,
	cutoff_frequency: f32,
	beta:             f32,
}

MatchedChirpFilterParameters :: struct {
	duration:      f32,
	min_frequency: f32,
	max_frequency: f32,
}

GenericFilterParameters :: struct {
	length: u32,
}

FilterParameters :: struct {
	kind:               FilterKind,
	sampling_frequency: f32,
	complex:            u32,

	using _: struct #raw_union {
		kaiser:        KaiserFilterParameters,
		matched_chirp: MatchedChirpFilterParameters,
		generic:       GenericFilterParameters,
	},
}

DataDescriptor :: struct {
	layout:        DataLayout,
	kind:          DataKind,
	contrast_mode: ContrastMode,
	dimensions:    [4]u32,
}

ParameterSet :: struct {
	emission_parameters:           EmissionParameters,
	input_filter:                  FilterParameters,
	output_points:                 [4]i32,
	transducer_channel_count:      [2]u16,
	transducer_tile_count:         [2]u16,
	transducer_element_pitch:      [2]f32,
	data_kind:                     DataKind,
	contrast_mode:                 ContrastMode,
	data_channel_count:            u32,
	receive_event_count:           u32,
	sample_count:                  u32,
	reconstruction_flags:          ReconstructionFlags,
	acquisition_kind:              AcquisitionKind,
	decode_mode:                   DecodeMode,
	sampling_mode:                 SamplingMode,
	sampling_frequency:            f32,
	demodulation_frequency:        f32,
	decimation_rate:               u32,
	speed_of_sound:                f32,
	time_offset:                   f32,
	f_number:                      f32,
	interpolation_mode:            InterpolationMode,
	readi_group_count:             u32,
	transducer_transforms:         [^]f32,
	sparse_elements:               [^]u16,
	focus_depths:                  [^]f32,
	tilting_angles:                [^]f32,
	origin_offsets:                [^]f32,
	transmit_receive_orientations: [^]u8,
	input_filter_generic_weights:  [^]f32,
	channel_mapping:               [^]u16,
}

PushParameters :: struct {
	voxel_transform:              [16]f32,
	focus_depth:                  f32,
	steering_angle:               f32,
	origin_offset:                f32,
	transmit_receive_orientation: u16,
	readi_group:                  u16,
	view_plane_tag:               ViewPlaneTag,
}

SimpleParameters :: struct {
	das_voxel_transform:           [16]f32,
	xdc_transform:                 [16]f32,
	xdc_element_pitch:             [2]f32,
	raw_data_dimensions:           [2]u32,
	focal_vector:                  [2]f32,
	transmit_receive_orientation:  u32,
	reconstruction_flags:          ReconstructionFlags,
	sample_count:                  u32,
	channel_count:                 u32,
	acquisition_count:             u32,
	acquisition_kind:              AcquisitionKind,
	decode_mode:                   DecodeMode,
	sampling_mode:                 SamplingMode,
	time_offset:                   f32,
	single_focus:                  u32,
	single_orientation:            u32,
	output_points:                 [4]i32,
	sampling_frequency:            f32,
	demodulation_frequency:        f32,
	speed_of_sound:                f32,
	f_number:                      f32,
	interpolation_mode:            InterpolationMode,
	decimation_rate:               u32,
	contrast_mode:                 ContrastMode,
	emission_parameters:           EmissionParameters,
	input_filter:                  FilterParameters,
	readi_group_count:             u32,
	readi_group:                   u32,
	channel_mapping:               [256]i16,
	sparse_elements:               [256]i16,
	transmit_receive_orientations: [256]u8,
	steering_angles:               [256]f32,
	focal_depths:                  [256]f32,
	data_kind:                     DataKind,
}

LiveImagingParameters :: struct {
	active:                         u32,
	save_enabled:                   u32,
	save_active:                    u32,
	acquisition_kind:               u32,
	acquisition_kind_enabled_flags: u64,
	transmit_power:                 f32,
	image_plane_offsets:            [4]f32,
	tgc_control_points:             [8]f32,
	save_name_tag_length:           i32,
	save_name_tag:                  [128]u8,
}

LibErrorKind :: enum i32 {
	None                        = 0,
	VersionMismatch             = 1,
	InvalidAccess               = 2,
	ParameterBlockOverflow      = 3,
	ParameterBlockUnallocated   = 4,
	InvalidDemodulationDataKind = 5,
	InvalidImagePlane           = 6,
	InvalidFilterKind           = 7,
	InvalidDataKind             = 8,
	InvalidContrastMode         = 9,
	BufferOverflow              = 10,
	DataSizeMismatch            = 11,
	WorkQueueFull               = 12,
	TransientSpaceOverflow      = 13,
	SharedMemory                = 14,
	SyncVariable                = 15,
	FrameSizeOverflow           = 16,
	EventCountOverflow          = 17,
	RFDataSizeOverflow          = 18,
	InvalidParameterRegister    = 19,
	ParameterSetOutOfMemory     = 20,
	ParameterSetInvalid         = 21,
}

@(default_calling_convention="c", link_prefix="beamformer_")
foreign lib {
	get_api_version            :: proc() -> u32 ---
	check_shared_memory_region :: proc() -> u32 ---
	get_last_error             :: proc() -> LibErrorKind ---
	get_last_error_string      :: proc() -> cstring ---
	error_string               :: proc(kind: LibErrorKind) -> cstring ---

	// NOTE: returns the maximum number of frames which may be beamformed with the provided
	// parameters before old frames are overwritten.
	//
	// returns U64_MAX on error. use beamformer_get_last_error() to determine why
	maximum_frames_for_parameters :: proc(^ParameterSet) -> u64 ---

	// NOTE: returns the maximum single rf dataset size that can be uploaded to the beamformer
	// returns U64_MAX on error. use beamformer_get_last_error() to determine why
	maximum_rf_data_size :: proc() -> u64 ---

	///////////////////////////
	// NOTE: Simple API
	/* Usage:
	*   - fill out a BeamformerSimpleParameters
	*     - filters need to be created with beamformer_create_filter, and the slot
	*       needs to be assigned in compute_stage_parameters
	*   - (Optional) allocate a buffer with enough space for all Float32 or Float32Complex output points
	*   - pass the data and parameters to beamformer_beamform_data()
	*     - pass 0 for out_data if you do not need the beamformed data returned
	*   - if the function was unsuccessful you can check the error with beamformer_get_last_error()
	*     or beamformer_get_last_error_string()
	*/
	beamform_data :: proc(bp: ^SimpleParameters, data: [^]byte, data_size: u32, out_data: [^]byte, timeout_ms: i32) -> u32 ---

	/* NOTE: sets timeout for all functions which may timeout but don't
	* take a timeout argument. The majority of such functions will not
	* timeout in the normal case and so passing a timeout parameter around
	* every where is cumbersome.
	*
	* timeout_ms: milliseconds (Default: 0)
	*
	* IMPORTANT: timeout of -1 will block forever */
	set_global_timeout :: proc(timeout_ms: u32) ---

	/* NOTE: pushes data and tries to immediately start a compute */
	push_data_with_compute :: proc(data: [^]byte, raw_descriptor: ^DataDescriptor, pp: ^PushParameters, parameter_register_index: u32) -> u32 ---

	/* NOTE: pushes new data to beamformer */
	push_data :: proc(data: rawptr, raw_descriptor: ^DataDescriptor, register_index: u32) -> u32 ---

	/* NOTE: starts a reconstruction on the most recently uploaded data.
	* useful to reconstruct a different region of the data. */
	start_compute :: proc(pp: ^PushParameters, parameter_register_index: u32) -> u32 ---

	/* Returns the last N beamformed frames, ordered from oldest to newest.
	* out_data: Preallocated output buffer.
	* out_data_size: Total output buffer size.
	* count: Number of frames to return.
	*
	* NOTE:
	* - Individual frame sizes are rounded up to BeamformerFrameAlignment bytes to prior export
	*
	* - Frame size is not guarenteed to be consistent between frames,
	*   it is the callers responsibility to know the correct dimensions of each frame.
	*
	* - The buffer will be filled one frame at a time from oldest to newest,
	*   if the output buffer is too small the most recent frames will be dropped.
	*/
	get_last_frames :: proc(out_data: [^]byte, out_data_size: u64, count: u32) -> u32 ---

	///////////////////////////
	// Parameter Configuration
	push_parameter_register :: proc(bp: ^ParameterSet, register_index: u32) -> u32 ---

	/* NOTE: releases resources associated with register. only really useful when shared
	* memory doesn't have enough memory to complete an action (e.g. TransientSpaceOverflow) */
	clear_parameter_register :: proc(register_index: u32) -> u32 ---

	//////////////////////////
	// Live Imaging Controls
	live_parameters_get_dirty_flag :: proc() -> i32 ---
	set_live_parameters            :: proc(^LiveImagingParameters) -> u32 ---
	get_live_parameters            :: proc() -> ^LiveImagingParameters ---
}

