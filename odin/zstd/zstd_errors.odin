/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 * All rights reserved.
 *
 * This source code is licensed under both the BSD-style license (found in the
 * LICENSE file in the root directory of this source tree) and the GPLv2 (found
 * in the COPYING file in the root directory of this source tree).
 * You may select, at your option, one of the above-listed licenses.
 */
package ornot_zstd

when ODIN_OS == .Windows {
    foreign import lib "../../out/zstd.lib"
}
when ODIN_OS == .Linux || ODIN_OS == .Darwin {
    foreign import lib "../../out/zstd.a"
}


/*-*********************************************
*  Error codes list
*-*********************************************
*  Error codes _values_ are pinned down since v1.3.1 only.
*  Therefore, don't rely on values if you may link to any version < v1.3.1.
*
*  Only values < 100 are considered stable.
*
*  note 1 : this API shall be used with static linking only.
*           dynamic linking is not yet officially supported.
*  note 2 : Prefer relying on the enum than on its value whenever possible
*           This is the only supported way to use the error list < v1.3.1
*  note 3 : ZSTD_isError() is always correct, whatever the library version.
**********************************************/
ErrorCode :: enum i32 {
	no_error                          = 0,
	GENERIC                           = 1,
	prefix_unknown                    = 10,
	version_unsupported               = 12,
	frameParameter_unsupported        = 14,
	frameParameter_windowTooLarge     = 16,
	corruption_detected               = 20,
	checksum_wrong                    = 22,
	literals_headerWrong              = 24,
	dictionary_corrupted              = 30,
	dictionary_wrong                  = 32,
	dictionaryCreation_failed         = 34,
	parameter_unsupported             = 40,
	parameter_combination_unsupported = 41,
	parameter_outOfBound              = 42,
	tableLog_tooLarge                 = 44,
	maxSymbolValue_tooLarge           = 46,
	maxSymbolValue_tooSmall           = 48,
	cannotProduce_uncompressedBlock   = 49,
	stabilityCondition_notRespected   = 50,
	stage_wrong                       = 60,
	init_missing                      = 62,
	memory_allocation                 = 64,
	workSpace_tooSmall                = 66,
	dstSize_tooSmall                  = 70,
	srcSize_wrong                     = 72,
	dstBuffer_null                    = 74,
	noForwardProgress_destFull        = 80,
	noForwardProgress_inputEmpty      = 82,

	/* following error codes are __NOT STABLE__, they can be removed or changed in future versions */
	frameIndex_tooLarge               = 100,
	seekableIO                        = 102,
	dstBuffer_wrong                   = 104,
	srcBuffer_wrong                   = 105,
	sequenceProducer_failed           = 106,
	externalSequences_invalid         = 107,
	maxCode                           = 120, /* never EVER use this value directly, it can change in future versions! Use ZSTD_isError() instead */
}

@(default_calling_convention="c", link_prefix="ZSTD_")
foreign lib {
	getErrorString :: proc(code: ErrorCode /**< Same as ZSTD_getErrorName, but using a `ZSTD_ErrorCode` enum argument */) -> cstring --- /**< Same as ZSTD_getErrorName, but using a `ZSTD_ErrorCode` enum argument */
}

