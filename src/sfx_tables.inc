; The sound-effect tables, a row for each effect.
; X16 ear-tuned overrides applied to rows: 0, 5, 6, 9, 10, 11, 12
sfx_pr: ; priority (bit0 = skip replay check)
        .byte 114, 112, 116, 119, 115, 104, 96, 240, 48, 254, 114, 114, 146, 225, 81, 2
sfx_cnt: ; duration in frames
        .byte 20, 14, 12, 80, 63, 5, 24, 128, 48, 240, 16, 16, 45, 64, 15, 14
sfx_fq: ; 8-bit base frequency (engine scales to PSG)
        .byte 58, 72, 208, 81, 64, 240, 64, 128, 16, 80, 44, 43, 81, 85, 128, 64
sfx_frch: ; per-frame freq delta (8-bit wrap = the warbles)
        .byte 254, 254, 243, 255, 0, 0, 0, 68, 0, 85, 254, 255, 239, 119, 123, 254
sfx_vch: ; fade mask: cnt & mask == 0 -> vol -4
        .byte 3, 3, 3, 15, 15, 255, 255, 31, 255, 7, 3, 3, 15, 255, 255, 3
sfx_wave: ; PSG waveform per effect
        .byte 32, 128, 192, 192, 192, 128, 128, 32, 64, 32, 64, 64, 128, 192, 128, 64
sfx_sus: ; sustain volume, PSG 0-60
        .byte 52, 60, 56, 60, 52, 16, 12, 52, 0, 56, 56, 60, 60, 56, 44, 40
sfx_rel: ; release: vol step per frame after cnt
        .byte 60, 60, 6, 1, 1, 60, 15, 3, 60, 60, 60, 60, 10, 15, 60, 60
sfx_atk: ; RAW SID attack/decay (unused)
        .byte 1, 9, 32, 8, 12, 0, 99, 24, 68, 17, 0, 0, 68, 17, 24, 9
mst2sfx: ; Master NOISE ID -> effect table row
        .byte 6, 5, 5, 0, 3, 0, 2, 9, 4, 1, 7, 7
