#include <jni.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "shine.h"

JNIEXPORT jint JNICALL
Java_com_pocketstudio_pocket_1studio_Mp3Encoder_nativeEncodePcm16ToMp3(
    JNIEnv *env,
    jobject thiz,
    jstring jWavPath,
    jstring jMp3Path,
    jlong dataOffset,
    jlong dataSize,
    jint sampleRate,
    jint channels,
    jint bitrateKbps) {
  (void)thiz;

  if (jWavPath == NULL || jMp3Path == NULL) return -1;
  if (channels != 1 && channels != 2) return -2;
  if (dataOffset < 0 || dataSize <= 0) return -3;
  if (shine_check_config((int)sampleRate, (int)bitrateKbps) < 0) return -4;

  const char *wavPath = (*env)->GetStringUTFChars(env, jWavPath, NULL);
  const char *mp3Path = (*env)->GetStringUTFChars(env, jMp3Path, NULL);
  if (wavPath == NULL || mp3Path == NULL) {
    if (wavPath != NULL) (*env)->ReleaseStringUTFChars(env, jWavPath, wavPath);
    if (mp3Path != NULL) (*env)->ReleaseStringUTFChars(env, jMp3Path, mp3Path);
    return -5;
  }

  int rc = 0;
  FILE *fin = NULL;
  FILE *fout = NULL;
  int16_t *pcmBuf = NULL;
  shine_t s = NULL;

  fin = fopen(wavPath, "rb");
  if (fin == NULL) {
    rc = -6;
    goto cleanup;
  }
  if (fseeko(fin, (off_t)dataOffset, SEEK_SET) != 0) {
    rc = -7;
    goto cleanup;
  }

  fout = fopen(mp3Path, "wb");
  if (fout == NULL) {
    rc = -8;
    goto cleanup;
  }

  shine_config_t config;
  memset(&config, 0, sizeof(config));
  shine_set_config_mpeg_defaults(&config.mpeg);
  config.wave.samplerate = (int)sampleRate;
  config.wave.channels = (int)channels;
  config.mpeg.mode = (channels == 1) ? SHINE_MONO : SHINE_JOINT_STEREO;
  config.mpeg.bitrate = (int)bitrateKbps;
  config.mpeg.quality = SHINE_QUALITY_MAX;

  s = shine_initialise(&config);
  if (s == NULL) {
    rc = -9;
    goto cleanup;
  }

  const int samplesPerPass = shine_samples_per_pass(s);
  const size_t chunkSamples = (size_t)samplesPerPass * (size_t)channels;
  const size_t chunkBytes = chunkSamples * sizeof(int16_t);
  pcmBuf = (int16_t *)malloc(chunkBytes);
  if (pcmBuf == NULL) {
    rc = -10;
    goto cleanup;
  }

  const long totalFrames = (long)(dataSize / ((jlong)channels * 2L));
  int written = 0;

  /* Write placeholder Xing/LAME Info frame at offset 0 for gapless playback */
  unsigned char *infoData = shine_info_frame(s, NULL, totalFrames, &written);
  int hasInfoFrame = 0;
  if (written > 0 && infoData != NULL) {
    if (fwrite(infoData, 1, (size_t)written, fout) == (size_t)written) {
      hasInfoFrame = 1;
    }
  }

  int64_t remaining = (int64_t)dataSize;
  while (remaining > 0) {
    size_t toRead = chunkBytes;
    if ((int64_t)toRead > remaining) {
      toRead = (size_t)remaining;
    }
    size_t got = fread(pcmBuf, 1, toRead, fin);
    if (got == 0) {
      break;
    }
    remaining -= (int64_t)got;
    if (got < chunkBytes) {
      memset(((unsigned char *)pcmBuf) + got, 0, chunkBytes - got);
    }

    unsigned char *out = shine_encode_buffer_interleaved(s, pcmBuf, &written);
    if (written < 0) {
      rc = -11;
      goto cleanup;
    }
    if (written > 0 && out != NULL) {
      if (fwrite(out, 1, (size_t)written, fout) != (size_t)written) {
        rc = -12;
        goto cleanup;
      }
    }
  }

  unsigned char *tail = shine_flush(s, &written);
  if (written < 0) {
    rc = -13;
    goto cleanup;
  }
  if (written > 0 && tail != NULL) {
    if (fwrite(tail, 1, (size_t)written, fout) != (size_t)written) {
      rc = -14;
      goto cleanup;
    }
  }

  /* Update Info frame with final frame count and padding */
  if (hasInfoFrame) {
    infoData = shine_info_frame(s, NULL, totalFrames, &written);
    if (written > 0 && infoData != NULL) {
      if (fseeko(fout, 0, SEEK_SET) == 0) {
        fwrite(infoData, 1, (size_t)written, fout);
      }
    }
  }

  if (fflush(fout) != 0) {
    rc = -15;
  }

cleanup:
  if (s != NULL) shine_close(s);
  if (pcmBuf != NULL) free(pcmBuf);
  if (fout != NULL) fclose(fout);
  if (fin != NULL) fclose(fin);
  (*env)->ReleaseStringUTFChars(env, jWavPath, wavPath);
  (*env)->ReleaseStringUTFChars(env, jMp3Path, mp3Path);
  return rc;
}
