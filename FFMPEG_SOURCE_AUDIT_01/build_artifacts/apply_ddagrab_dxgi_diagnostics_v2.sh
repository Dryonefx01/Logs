#!/usr/bin/env bash
# Add read-only DXGI timing/counter diagnostics to FFmpeg's ddagrab source.
# Does not change capture timing, PTS generation, duplication policy, or image processing.
set -u

ROOT="${FFMPEG_SRC_ROOT:-$HOME/ffmpeg-n91}"
SRC="$ROOT/libavfilter/vsrc_ddagrab.c"
BACKUP="$SRC.before_dxgi_diagnostics_v2.bak"
LOG="/c/bin/build_ddagrab_dxgi_diagnostics_v2.log"
OUT="/c/bin/ffmpeg_d3d11_dxgi_diag.exe"

printf '\n============================================\n'
printf ' 1. COMPROBACIONES\n'
printf '============================================\n'

if [ ! -d "$ROOT" ] || [ ! -f "$SRC" ]; then
    echo "ERROR: No se encuentra el proyecto o libavfilter/vsrc_ddagrab.c: $ROOT"
    return 1 2>/dev/null || exit 1
fi

if ! command -v perl >/dev/null 2>&1; then
    echo "ERROR: Perl no esta disponible en MSYS2."
    return 1 2>/dev/null || exit 1
fi

if grep -Fq 'DXGI_DIAG_V2' "$SRC"; then
    echo "ERROR: La instrumentacion DXGI v2 ya aparece en el fuente."
    return 1 2>/dev/null || exit 1
fi

if [ -f "$BACKUP" ]; then
    if ! cmp -s "$SRC" "$BACKUP"; then
        echo "ERROR: El respaldo v2 ya existe y el fuente difiere de el."
        echo "No se sobrescribira ningun archivo. Revisa el fuente y el respaldo."
        return 1 2>/dev/null || exit 1
    fi
else
    cp -p "$SRC" "$BACKUP" || {
        echo "ERROR: No se pudo crear el respaldo."
        return 1 2>/dev/null || exit 1
    }
fi

echo "Fuente: $SRC"
echo "Respaldo: $BACKUP"

cd "$ROOT" || { echo "ERROR: No se pudo entrar al proyecto."; exit 1; }

printf '\n============================================\n'
printf ' 2. INSERTANDO INSTRUMENTACION\n'
printf '============================================\n'

perl - "$SRC" <<'PERL'
use strict;
use warnings;

my ($src) = @ARGV;
open my $fh, '<', $src or die "No se pudo abrir el fuente: $!\n";
local $/;
my $text = <$fh>;
close $fh;

sub replace_once {
    my ($name, $old, $new) = @_;
    my $pos = index($text, $old);
    die "ERROR: No se encontro el bloque: $name\n" if $pos < 0;
    die "ERROR: El bloque aparece mas de una vez: $name\n"
        if index($text, $old, $pos + length($old)) >= 0;
    substr($text, $pos, length($old), $new);
    print "Correcto: $name\n";
}

# A. Add counters to DdagrabContext. The user's source has this exact field.
my $old = '    int        dup_frames;';
my $new_struct = <<'NEW';
    int        dup_frames;

    /* DXGI_DIAG_V2: read-only diagnostics; never changes capture behavior. */
    int      diag_enabled;
    int64_t  diag_qpc_frequency;
    int64_t  diag_start_qpc;
    int64_t  diag_last_present_qpc;
    int64_t  diag_acquire_calls;
    int64_t  diag_acquire_success;
    int64_t  diag_wait_timeouts;
    int64_t  diag_acquire_errors;
    int64_t  diag_acquire_ticks_total;
    int64_t  diag_acquire_ticks_max;
    int64_t  diag_present_returns;
    int64_t  diag_accumulated_frames;
    int64_t  diag_accumulated_extra;
    int64_t  diag_accumulated_gt1;
    int64_t  diag_accumulated_max;
    int64_t  diag_pointer_updates;
    int64_t  diag_pointer_only;
    int64_t  diag_no_image_no_pointer;
    int64_t  diag_buffer_reuse;
    int64_t  diag_pointer_shape_updates;
    int64_t  diag_rects_coalesced;
    int64_t  diag_protected_masked;
    int64_t  diag_metadata_bytes_total;
    int64_t  diag_metadata_bytes_max;
    int64_t  diag_present_zero;
    int64_t  diag_accumulated_zero;
    int64_t  diag_present_accum_mismatch;
    int64_t  diag_interval_count;
    int64_t  diag_interval_ticks_total;
    int64_t  diag_interval_ticks_min;
    int64_t  diag_interval_ticks_max;
    int64_t  diag_interval_nonpositive;
    int64_t  diag_interval_lt_8ms;
    int64_t  diag_interval_8_12ms;
    int64_t  diag_interval_12_16ms;
    int64_t  diag_interval_16_20ms;
    int64_t  diag_interval_20_33ms;
    int64_t  diag_interval_33_50ms;
    int64_t  diag_interval_ge_50ms;
    int64_t  diag_window_start_qpc;
    int64_t  diag_window_success;
    int64_t  diag_window_timeouts;
    int64_t  diag_window_errors;
    int64_t  diag_window_present_returns;
    int64_t  diag_window_accumulated_frames;
    int64_t  diag_window_pointer_updates;
    int64_t  diag_window_pointer_only;
    int64_t  diag_window_buffer_reuse;
    int64_t  diag_window_interval_count;
    int64_t  diag_window_interval_ticks_total;
    int64_t  diag_window_interval_ticks_max;
NEW
replace_once('Contadores DXGI', $old, $new_struct);

# B. Insert helper routines before release_resource().
$old = <<'OLD';
#define OFFSET(x) offsetof(DdagrabContext, x)
OLD
my $new_helpers = <<'NEW';
/* DXGI_DIAG_V2 */
static void ddagrab_diag_start(AVFilterContext *avctx)
{
    DdagrabContext *dda = avctx->priv;
    LARGE_INTEGER frequency, now;

    dda->diag_enabled = 0;
    if (!QueryPerformanceFrequency(&frequency) ||
        !QueryPerformanceCounter(&now) || frequency.QuadPart <= 0) {
        av_log(avctx, AV_LOG_WARNING,
               "DXGI_DIAG_V2: QueryPerformanceCounter unavailable; diagnostics disabled.\n");
        return;
    }

    dda->diag_qpc_frequency = frequency.QuadPart;
    dda->diag_start_qpc = now.QuadPart;
    dda->diag_window_start_qpc = now.QuadPart;
    dda->diag_last_present_qpc = 0;
    dda->diag_enabled = 1;
    av_log(avctx, AV_LOG_VERBOSE,
           "DXGI_DIAG_V2: enabled; QPC frequency=%lld ticks/s.\n",
           (long long)dda->diag_qpc_frequency);
}

static void ddagrab_diag_log_window(AVFilterContext *avctx,
                                    int64_t now_qpc, int force)
{
    DdagrabContext *dda = avctx->priv;
    int64_t elapsed_ticks;
    double seconds, return_fps, represented_fps;
    double avg_gap_ms = 0.0, max_gap_ms = 0.0;

    if (!dda->diag_enabled || !dda->diag_qpc_frequency ||
        !dda->diag_window_start_qpc)
        return;

    elapsed_ticks = now_qpc - dda->diag_window_start_qpc;
    if (elapsed_ticks <= 0 || (!force && elapsed_ticks < dda->diag_qpc_frequency))
        return;

    seconds = (double)elapsed_ticks / (double)dda->diag_qpc_frequency;
    return_fps = (double)dda->diag_window_present_returns / seconds;
    represented_fps = (double)dda->diag_window_accumulated_frames / seconds;

    if (dda->diag_window_interval_count > 0) {
        avg_gap_ms = (double)dda->diag_window_interval_ticks_total * 1000.0 /
                     ((double)dda->diag_qpc_frequency * dda->diag_window_interval_count);
        max_gap_ms = (double)dda->diag_window_interval_ticks_max * 1000.0 /
                     (double)dda->diag_qpc_frequency;
    }

    av_log(avctx, AV_LOG_INFO,
           "DXGI_DIAG_V2 SECOND: span=%.3fs acquire_ok=%lld timeouts=%lld errors=%lld image_returns=%lld return_fps=%.2f accumulated=%lld estimated_present_fps=%.2f pointer_updates=%lld pointer_only=%lld buffer_reuse=%lld gap_avg=%.3fms gap_max=%.3fms\n",
           seconds,
           (long long)dda->diag_window_success,
           (long long)dda->diag_window_timeouts,
           (long long)dda->diag_window_errors,
           (long long)dda->diag_window_present_returns,
           return_fps,
           (long long)dda->diag_window_accumulated_frames,
           represented_fps,
           (long long)dda->diag_window_pointer_updates,
           (long long)dda->diag_window_pointer_only,
           (long long)dda->diag_window_buffer_reuse,
           avg_gap_ms, max_gap_ms);

    dda->diag_window_start_qpc = now_qpc;
    dda->diag_window_success = 0;
    dda->diag_window_timeouts = 0;
    dda->diag_window_errors = 0;
    dda->diag_window_present_returns = 0;
    dda->diag_window_accumulated_frames = 0;
    dda->diag_window_pointer_updates = 0;
    dda->diag_window_pointer_only = 0;
    dda->diag_window_buffer_reuse = 0;
    dda->diag_window_interval_count = 0;
    dda->diag_window_interval_ticks_total = 0;
    dda->diag_window_interval_ticks_max = 0;
}

static void ddagrab_diag_record_frame(DdagrabContext *dda,
                                      const DXGI_OUTDUPL_FRAME_INFO *info)
{
    int has_present = info->LastPresentTime.QuadPart != 0 &&
                      info->AccumulatedFrames != 0;
    int has_mouse = info->LastMouseUpdateTime.QuadPart != 0;

    if (has_mouse) {
        dda->diag_pointer_updates++;
        dda->diag_window_pointer_updates++;
    }
    if (info->PointerShapeBufferSize)
        dda->diag_pointer_shape_updates++;
    if (info->RectsCoalesced)
        dda->diag_rects_coalesced++;
    if (info->ProtectedContentMaskedOut)
        dda->diag_protected_masked++;

    dda->diag_metadata_bytes_total += info->TotalMetadataBufferSize;
    if ((int64_t)info->TotalMetadataBufferSize > dda->diag_metadata_bytes_max)
        dda->diag_metadata_bytes_max = info->TotalMetadataBufferSize;

    if (info->LastPresentTime.QuadPart && !info->AccumulatedFrames) {
        dda->diag_accumulated_zero++;
        dda->diag_present_accum_mismatch++;
    }
    if (!info->LastPresentTime.QuadPart && info->AccumulatedFrames) {
        dda->diag_present_zero++;
        dda->diag_present_accum_mismatch++;
    }

    if (!has_present) {
        if (has_mouse) {
            dda->diag_pointer_only++;
            dda->diag_window_pointer_only++;
        } else {
            dda->diag_no_image_no_pointer++;
        }
        return;
    }

    dda->diag_present_returns++;
    dda->diag_window_present_returns++;
    dda->diag_window_accumulated_frames += info->AccumulatedFrames;
    dda->diag_accumulated_frames += info->AccumulatedFrames;
    if (info->AccumulatedFrames > 1) {
        dda->diag_accumulated_gt1++;
        dda->diag_accumulated_extra += info->AccumulatedFrames - 1;
    }
    if ((int64_t)info->AccumulatedFrames > dda->diag_accumulated_max)
        dda->diag_accumulated_max = info->AccumulatedFrames;

    if (dda->diag_last_present_qpc) {
        int64_t delta = info->LastPresentTime.QuadPart - dda->diag_last_present_qpc;
        if (delta <= 0) {
            dda->diag_interval_nonpositive++;
        } else {
            double ms = (double)delta * 1000.0 /
                        (double)dda->diag_qpc_frequency;
            dda->diag_interval_count++;
            dda->diag_interval_ticks_total += delta;
            dda->diag_window_interval_count++;
            dda->diag_window_interval_ticks_total += delta;
            if (delta > dda->diag_window_interval_ticks_max)
                dda->diag_window_interval_ticks_max = delta;
            if (!dda->diag_interval_ticks_min || delta < dda->diag_interval_ticks_min)
                dda->diag_interval_ticks_min = delta;
            if (delta > dda->diag_interval_ticks_max)
                dda->diag_interval_ticks_max = delta;

            if (ms < 8.0)
                dda->diag_interval_lt_8ms++;
            else if (ms < 12.0)
                dda->diag_interval_8_12ms++;
            else if (ms < 16.0)
                dda->diag_interval_12_16ms++;
            else if (ms < 20.0)
                dda->diag_interval_16_20ms++;
            else if (ms < 33.0)
                dda->diag_interval_20_33ms++;
            else if (ms < 50.0)
                dda->diag_interval_33_50ms++;
            else
                dda->diag_interval_ge_50ms++;
        }
    }
    dda->diag_last_present_qpc = info->LastPresentTime.QuadPart;
}

static void ddagrab_diag_summary(AVFilterContext *avctx)
{
    DdagrabContext *dda = avctx->priv;
    LARGE_INTEGER now;
    int64_t elapsed_ticks;
    double seconds, acquire_avg_ms = 0.0, acquire_max_ms = 0.0;
    double interval_avg_ms = 0.0, interval_min_ms = 0.0, interval_max_ms = 0.0;
    double image_return_fps = 0.0, represented_present_fps = 0.0;

    if (!dda->diag_enabled || !QueryPerformanceCounter(&now))
        return;

    ddagrab_diag_log_window(avctx, now.QuadPart, 1);
    elapsed_ticks = now.QuadPart - dda->diag_start_qpc;
    seconds = elapsed_ticks > 0 ?
        (double)elapsed_ticks / (double)dda->diag_qpc_frequency : 0.0;

    if (dda->diag_acquire_calls > 0) {
        acquire_avg_ms = (double)dda->diag_acquire_ticks_total * 1000.0 /
                         ((double)dda->diag_qpc_frequency * dda->diag_acquire_calls);
        acquire_max_ms = (double)dda->diag_acquire_ticks_max * 1000.0 /
                         (double)dda->diag_qpc_frequency;
    }
    if (dda->diag_interval_count > 0) {
        interval_avg_ms = (double)dda->diag_interval_ticks_total * 1000.0 /
                          ((double)dda->diag_qpc_frequency * dda->diag_interval_count);
        interval_min_ms = (double)dda->diag_interval_ticks_min * 1000.0 /
                          (double)dda->diag_qpc_frequency;
        interval_max_ms = (double)dda->diag_interval_ticks_max * 1000.0 /
                          (double)dda->diag_qpc_frequency;
    }
    if (seconds > 0.0) {
        image_return_fps = (double)dda->diag_present_returns / seconds;
        represented_present_fps = (double)dda->diag_accumulated_frames / seconds;
    }

    av_log(avctx, AV_LOG_INFO,
           "DXGI_DIAG_V2 SUMMARY: duration=%.3fs acquire_calls=%lld success=%lld timeouts=%lld errors=%lld acquire_avg=%.3fms acquire_max=%.3fms\n",
           seconds, (long long)dda->diag_acquire_calls,
           (long long)dda->diag_acquire_success,
           (long long)dda->diag_wait_timeouts,
           (long long)dda->diag_acquire_errors,
           acquire_avg_ms, acquire_max_ms);

    av_log(avctx, AV_LOG_INFO,
           "DXGI_DIAG_V2 IMAGE: image_returns=%lld return_rate=%.2f/s accumulated_frames=%lld estimated_present_rate=%.2f/s accumulated_extra=%lld multi_accum_events=%lld accumulated_max=%lld\n",
           (long long)dda->diag_present_returns, image_return_fps,
           (long long)dda->diag_accumulated_frames, represented_present_fps,
           (long long)dda->diag_accumulated_extra,
           (long long)dda->diag_accumulated_gt1,
           (long long)dda->diag_accumulated_max);

    av_log(avctx, AV_LOG_INFO,
           "DXGI_DIAG_V2 INTERVALS: samples=%lld avg=%.3fms min=%.3fms max=%.3fms nonpositive=%lld bins_ms={<8:%lld,8-12:%lld,12-16:%lld,16-20:%lld,20-33:%lld,33-50:%lld,>=50:%lld}\n",
           (long long)dda->diag_interval_count, interval_avg_ms,
           interval_min_ms, interval_max_ms,
           (long long)dda->diag_interval_nonpositive,
           (long long)dda->diag_interval_lt_8ms,
           (long long)dda->diag_interval_8_12ms,
           (long long)dda->diag_interval_12_16ms,
           (long long)dda->diag_interval_16_20ms,
           (long long)dda->diag_interval_20_33ms,
           (long long)dda->diag_interval_33_50ms,
           (long long)dda->diag_interval_ge_50ms);

    av_log(avctx, AV_LOG_INFO,
           "DXGI_DIAG_V2 POINTER/METADATA: mouse_updates=%lld pointer_only=%lld no_image_no_pointer=%lld buffer_reuse=%lld shape_updates=%lld rects_coalesced=%lld protected_masked=%lld metadata_bytes_total=%lld metadata_bytes_max=%lld zero_present=%lld zero_accum=%lld present_accum_mismatch=%lld\n",
           (long long)dda->diag_pointer_updates,
           (long long)dda->diag_pointer_only,
           (long long)dda->diag_no_image_no_pointer,
           (long long)dda->diag_buffer_reuse,
           (long long)dda->diag_pointer_shape_updates,
           (long long)dda->diag_rects_coalesced,
           (long long)dda->diag_protected_masked,
           (long long)dda->diag_metadata_bytes_total,
           (long long)dda->diag_metadata_bytes_max,
           (long long)dda->diag_present_zero,
           (long long)dda->diag_accumulated_zero,
           (long long)dda->diag_present_accum_mismatch);
}

#define OFFSET(x) offsetof(DdagrabContext, x)
NEW
replace_once('Funciones de medicion DXGI', $old, $new_helpers);

# C. Add summary at the very start of uninit, before releasing DXGI objects.
$old = <<'OLD';
static av_cold void ddagrab_uninit(AVFilterContext *avctx)
{
    DdagrabContext *dda = avctx->priv;

    release_resource(&dda->blend_state);
OLD
my $new_uninit = <<'NEW';
static av_cold void ddagrab_uninit(AVFilterContext *avctx)
{
    DdagrabContext *dda = avctx->priv;

    ddagrab_diag_summary(avctx);

    release_resource(&dda->blend_state);
NEW
replace_once('Resumen al cerrar DDAgrab', $old, $new_uninit);

# D. Add timing locals inside next_frame_internal.
$old = <<'OLD';
static int next_frame_internal(AVFilterContext *avctx, ID3D11Texture2D **desktop_texture, int need_frame)
{
    DXGI_OUTDUPL_FRAME_INFO frame_info;
    DdagrabContext *dda = avctx->priv;
    IDXGIResource *desktop_resource = NULL;
    HRESULT hr;
    int ret;

    hr = IDXGIOutputDuplication_AcquireNextFrame(
OLD
my $new_nextframe = <<'NEW';
static int next_frame_internal(AVFilterContext *avctx, ID3D11Texture2D **desktop_texture, int need_frame)
{
    DXGI_OUTDUPL_FRAME_INFO frame_info;
    DdagrabContext *dda = avctx->priv;
    IDXGIResource *desktop_resource = NULL;
    HRESULT hr;
    int ret;
    LARGE_INTEGER diag_qpc_begin = { 0 };
    LARGE_INTEGER diag_qpc_end = { 0 };
    int64_t diag_acquire_ticks = 0;

    if (dda->diag_enabled)
        QueryPerformanceCounter(&diag_qpc_begin);

    hr = IDXGIOutputDuplication_AcquireNextFrame(
NEW
replace_once('Medicion de duracion de AcquireNextFrame', $old, $new_nextframe);

# E. Record AcquireNextFrame timing immediately after the call.
$old = <<'OLD';
        &frame_info,
        &desktop_resource);
    if (hr == DXGI_ERROR_WAIT_TIMEOUT) {
        return AVERROR(EAGAIN);
OLD
my $new_timeout = <<'NEW';
        &frame_info,
        &desktop_resource);

    if (dda->diag_enabled) {
        QueryPerformanceCounter(&diag_qpc_end);
        diag_acquire_ticks = diag_qpc_end.QuadPart - diag_qpc_begin.QuadPart;
        dda->diag_acquire_calls++;
        dda->diag_acquire_ticks_total += diag_acquire_ticks > 0 ? diag_acquire_ticks : 0;
        if (diag_acquire_ticks > dda->diag_acquire_ticks_max)
            dda->diag_acquire_ticks_max = diag_acquire_ticks;
    }

    if (hr == DXGI_ERROR_WAIT_TIMEOUT) {
        if (dda->diag_enabled) {
            dda->diag_wait_timeouts++;
            dda->diag_window_timeouts++;
            ddagrab_diag_log_window(avctx, diag_qpc_end.QuadPart, 0);
        }
        return AVERROR(EAGAIN);
NEW
replace_once('Contabilizacion de timeouts DXGI', $old, $new_timeout);

# F. Count non-timeout acquisition failures.
$old = <<'OLD';
    } else if (FAILED(hr)) {
        av_log(avctx, AV_LOG_ERROR, "AcquireNextFrame failed: %lx\n", hr);
        return AVERROR_EXTERNAL;
    }

    if (dda->draw_mouse) {
OLD
my $new_errors = <<'NEW';
    } else if (FAILED(hr)) {
        if (dda->diag_enabled) {
            dda->diag_acquire_errors++;
            dda->diag_window_errors++;
            ddagrab_diag_log_window(avctx, diag_qpc_end.QuadPart, 0);
        }
        av_log(avctx, AV_LOG_ERROR, "AcquireNextFrame failed: %lx\n", hr);
        return AVERROR_EXTERNAL;
    }

    if (dda->diag_enabled) {
        dda->diag_acquire_success++;
        dda->diag_window_success++;
        ddagrab_diag_record_frame(dda, &frame_info);
        ddagrab_diag_log_window(avctx, diag_qpc_end.QuadPart, 0);
    }

    if (dda->draw_mouse) {
NEW
replace_once('Contabilizacion de adquisiciones DXGI', $old, $new_errors);


# G. Count successful acquisitions that reuse the previous desktop texture.
$old = <<'OLD';
        av_log(avctx, AV_LOG_TRACE, "Returning internal buffer for a frame!\n");
        ID3D11Texture2D_AddRef(dda->buffer_texture);
OLD
my $new_reuse = <<'NEW';
        if (dda->diag_enabled) {
            dda->diag_buffer_reuse++;
            dda->diag_window_buffer_reuse++;
        }
        av_log(avctx, AV_LOG_TRACE, "Returning internal buffer for a frame!\n");
        ID3D11Texture2D_AddRef(dda->buffer_texture);
NEW
replace_once('Reutilizacion de la textura anterior', $old, $new_reuse);

# H. Enable diagnostics after the probing frame and normal filter setup.
$old = <<'OLD';
    outlink->time_base = (AVRational){1, TIMER_RES};
    l->frame_rate = dda->framerate;

    return 0;
OLD
my $new_config = <<'NEW';
    outlink->time_base = (AVRational){1, TIMER_RES};
    l->frame_rate = dda->framerate;

    /* Start after probe_output_format() so startup probing is excluded. */
    ddagrab_diag_start(avctx);

    return 0;
NEW
replace_once('Inicio de medicion despues del sondeo inicial', $old, $new_config);

# H. Only write the file after every expected insertion succeeded.
my $tmp = "$src.dxgi_diag_v2.tmp";
open my $out, '>', $tmp or die "No se pudo crear el archivo temporal: $!\n";
print {$out} $text or die "No se pudo escribir el archivo temporal: $!\n";
close $out or die "No se pudo cerrar el archivo temporal: $!\n";
rename($tmp, $src) or die "No se pudo reemplazar el fuente: $!\n";

print "\nInstrumentacion DXGI v2 guardada atomicamente.\n";
PERL

PATCH_RESULT=$?
if [ "$PATCH_RESULT" -ne 0 ]; then
    echo "ERROR: No se completaron todas las inserciones; no se escribio el fuente."
    return 1 2>/dev/null || exit 1
fi

printf '\n============================================\n'
printf ' 3. VALIDANDO FUENTE\n'
printf '============================================\n'
if ! git diff --check -- "$SRC"; then
    echo "ERROR: git diff --check encontro problemas. No se compilara."
    return 1 2>/dev/null || exit 1
fi

grep -n 'DXGI_DIAG_V2' "$SRC"

if [ "${DXGI_DIAG_PATCH_ONLY:-0}" = "1" ]; then
    echo "Modo PATCH_ONLY: no se compila."
    exit 0
fi

printf '\n============================================\n'
printf ' 4. RECOMPILANDO FFMPEG\n'
printf '============================================\n'
make -j6 > "$LOG" 2>&1
BUILD_RESULT=$?
tail -n 35 "$LOG"
if [ "$BUILD_RESULT" -ne 0 ]; then
    echo "ERROR: La compilacion fallo. Registro: $LOG"
    return 1 2>/dev/null || exit 1
fi

if [ ! -s "$ROOT/ffmpeg.exe" ]; then
    echo "ERROR: No se encontro el ejecutable compilado."
    return 1 2>/dev/null || exit 1
fi
cp -f "$ROOT/ffmpeg.exe" "$OUT" || {
    echo "ERROR: No se pudo copiar el ejecutable de diagnostico."
    return 1 2>/dev/null || exit 1
}

echo
echo "============================================"
echo " PROCEDIMIENTO COMPLETADO"
echo "============================================"
echo "Ejecutable: C:\\bin\\ffmpeg_d3d11_dxgi_diag.exe"
echo "Respaldo: $BACKUP"
echo "Registro: $LOG"
echo
echo "Opciones DDAgrab:"
"$OUT" -hide_banner -h filter=ddagrab | grep -E 'dup_frames|framerate|draw_mouse'
echo
echo "La terminal permanece abierta."
