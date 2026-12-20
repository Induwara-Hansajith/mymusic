package com.ryanheise.just_audio;

import androidx.media3.common.C;
import androidx.media3.common.audio.AudioProcessor;
import androidx.media3.common.audio.BaseAudioProcessor;
import java.nio.ByteBuffer;
import java.util.Arrays;

/**
 * Sample-accurate Media3 AudioProcessor implementing:
 *  - True Ear-to-Ear 8D Binaural Spatializer (<120Hz mono sub anchor, ILD, fractional ITD, rear occlusion, room tap)
 *  - Multi-stage Club Sub-Bass Boost + Punch (62Hz + 105Hz peaking, 260Hz mud-cut, warmth saturator, 32Hz HPF)
 *  - Mid/Side Stereo Expander (140Hz side HPF + 12ms Haas micro-delay)
 *  - DJ Resonance Filter Sweep (LPF / HPF)
 *  - Stereo Schroeder Room Reverb (Studio / Club / Arena)
 *  - Per-deck AutoMix 200Hz bass-swap & LPF sweep
 */
public final class SpatialDspAudioProcessor extends BaseAudioProcessor {
    private static final float TWO_PI = (float) (Math.PI * 2.0);
    private static final float INV_32768 = 1.0f / 32768.0f;
    private static final int PAN_TABLE_SIZE = 1024;
    private static final float[] PAN_LEFT = new float[PAN_TABLE_SIZE + 1];
    private static final float[] PAN_RIGHT = new float[PAN_TABLE_SIZE + 1];
    private static final float[] PAN_LEFT_EAR = new float[PAN_TABLE_SIZE + 1];
    private static final float[] PAN_RIGHT_EAR = new float[PAN_TABLE_SIZE + 1];
    private static final int OCC_ALPHA_TABLE_SIZE = 64;

    static {
        for (int i = 0; i <= PAN_TABLE_SIZE; i++) {
            double pan = (i * 2.0 / PAN_TABLE_SIZE) - 1.0;
            float left = (float) Math.sqrt((1.0 - pan) * 0.5);
            float right = (float) Math.sqrt((1.0 + pan) * 0.5);
            PAN_LEFT[i] = left;
            PAN_RIGHT[i] = right;
            PAN_LEFT_EAR[i] = (float) Math.pow(left, 1.35);
            PAN_RIGHT_EAR[i] = (float) Math.pow(right, 1.35);
        }
    }

    private volatile int audioSessionId = 0;
    private int sampleRate = 44100;

    // Smooth phase for 8D orbit (shared across buffers for sample accuracy)
    private double orbitPhase = 0.0;
    private double orbitSin = 0.0;
    private double orbitCos = 1.0;
    private final float[] occAlphaTable = new float[OCC_ALPHA_TABLE_SIZE + 1];
    private int occAlphaSampleRate = 0;

    // 1-pole crossover & side HPF states
    private float subLpL = 0f, subLpR = 0f;
    private float sideHpState = 0f, sidePrevIn = 0f;
    private float occLpL = 0f, occLpR = 0f;

    // Biquad states: [x1, x2, y1, y2] per L/R
    private final float[] stHpfL = new float[4], stHpfR = new float[4];
    private final float[] stSubL = new float[4], stSubR = new float[4];
    private final float[] stPunchL = new float[4], stPunchR = new float[4];
    private final float[] stDipL = new float[4], stDipR = new float[4];
    private final float[] stDjL = new float[4], stDjR = new float[4];
    private final float[] stMixBassL = new float[4], stMixBassR = new float[4];
    private final float[] stMixLpfL = new float[4], stMixLpfR = new float[4];

    // Biquad coefficients: b0, b1, b2, a1, a2
    private final float[] cHpf = {1f, 0f, 0f, 0f, 0f};
    private final float[] cSub = {1f, 0f, 0f, 0f, 0f};
    private final float[] cPunch = {1f, 0f, 0f, 0f, 0f};
    private final float[] cDip = {1f, 0f, 0f, 0f, 0f};
    private final float[] cDj = {1f, 0f, 0f, 0f, 0f};
    private final float[] cMixBass = {1f, 0f, 0f, 0f, 0f};
    private final float[] cMixLpf = {1f, 0f, 0f, 0f, 0f};

    // Cached parameters to avoid recomputing trig per sample
    private float lastBassBoost = -1f;
    private boolean lastBassPunch = false;
    private float lastDjFilter = 99f;
    private float lastMixBassDb = 99f;
    private float lastMixLpfHz = -1f;
    private int lastSr = 0;

    // ITD & Haas delay ring buffers
    private static final int ITD_CAP = 256;
    private final float[] itdBufL = new float[ITD_CAP];
    private final float[] itdBufR = new float[ITD_CAP];
    private int itdIdx = 0;

    private static final int HAAS_CAP = 2048;
    private final float[] haasBuf = new float[HAAS_CAP];
    private int haasIdx = 0;

    // 4-comb stereo reverb delay lines
    private static final int[] COMB_LEN_L = {1116, 1188, 1277, 1356};
    private static final int[] COMB_LEN_R = {1139, 1211, 1300, 1379};
    private float[][] combL;
    private float[][] combR;
    private final int[] combIdxL = new int[4];
    private final int[] combIdxR = new int[4];
    private final float[] combLpL = new float[4];
    private final float[] combLpR = new float[4];

    public SpatialDspAudioProcessor() {
        initReverbBuffers(44100);
    }

    public void setAudioSessionId(int sessionId) {
        this.audioSessionId = sessionId;
    }

    private void initReverbBuffers(int sr) {
        float scale = sr / 44100.0f;
        combL = new float[4][];
        combR = new float[4][];
        for (int i = 0; i < 4; i++) {
            combL[i] = new float[Math.max(128, Math.round(COMB_LEN_L[i] * scale))];
            combR[i] = new float[Math.max(128, Math.round(COMB_LEN_R[i] * scale))];
            combIdxL[i] = 0;
            combIdxR[i] = 0;
            combLpL[i] = 0f;
            combLpR[i] = 0f;
        }
    }

    @Override
    protected AudioFormat onConfigure(AudioFormat inputAudioFormat) throws UnhandledAudioFormatException {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT || inputAudioFormat.channelCount != 2) {
            return AudioFormat.NOT_SET;
        }
        int sr = inputAudioFormat.sampleRate > 0 ? inputAudioFormat.sampleRate : 44100;
        if (sr != this.sampleRate) {
            this.sampleRate = sr;
            initReverbBuffers(sr);
            lastSr = 0;
        }
        return inputAudioFormat;
    }

    @Override
    public boolean isActive() {
        return outputAudioFormat != AudioFormat.NOT_SET;
    }

    @Override
    protected void onFlush() {
        clearFilterStates();
    }

    @Override
    protected void onReset() {
        clearFilterStates();
    }

    private void clearFilterStates() {
        orbitSin = Math.sin(orbitPhase);
        orbitCos = Math.cos(orbitPhase);
        subLpL = 0f; subLpR = 0f;
        sideHpState = 0f; sidePrevIn = 0f;
        occLpL = 0f; occLpR = 0f;
        Arrays.fill(stHpfL, 0f); Arrays.fill(stHpfR, 0f);
        Arrays.fill(stSubL, 0f); Arrays.fill(stSubR, 0f);
        Arrays.fill(stPunchL, 0f); Arrays.fill(stPunchR, 0f);
        Arrays.fill(stDipL, 0f); Arrays.fill(stDipR, 0f);
        Arrays.fill(stDjL, 0f); Arrays.fill(stDjR, 0f);
        Arrays.fill(stMixBassL, 0f); Arrays.fill(stMixBassR, 0f);
        Arrays.fill(stMixLpfL, 0f); Arrays.fill(stMixLpfR, 0f);
        Arrays.fill(itdBufL, 0f); Arrays.fill(itdBufR, 0f);
        Arrays.fill(haasBuf, 0f);
        if (combL != null) {
            for (int i = 0; i < 4; i++) {
                Arrays.fill(combL[i], 0f);
                Arrays.fill(combR[i], 0f);
                combLpL[i] = 0f;
                combLpR[i] = 0f;
            }
        }
    }

    @Override
    public void queueInput(ByteBuffer inputBuffer) {
        int remaining = inputBuffer.remaining();
        if (remaining <= 0) return;

        String orbitMode = SpatialDspEngine.orbitMode;
        float orbitIntensity = SpatialDspEngine.orbitIntensity;
        float stereoWidth = SpatialDspEngine.stereoWidth;
        float djFilter = SpatialDspEngine.djFilter;
        boolean bassPunch = SpatialDspEngine.bassPunch;
        float bassBoost = SpatialDspEngine.bassBoost;
        String reverbPreset = SpatialDspEngine.reverbPreset;
        float reverbLevel = SpatialDspEngine.reverbLevel;

        SpatialDspEngine.DeckMixState mixState = SpatialDspEngine.getDeckMixState(audioSessionId);
        float mixBassDb = mixState != null ? mixState.bassCutDb : 0f;
        float mixLpfHz = mixState != null ? mixState.lpfHz : 22050f;

        boolean has8d = !"off".equals(orbitMode);
        boolean hasWidth = Math.abs(stereoWidth - 1.0f) > 0.03f;
        boolean hasDjFilter = Math.abs(djFilter) > 0.03f;
        boolean hasBass = bassPunch || bassBoost > 0.02f;
        boolean hasReverb = !"off".equals(reverbPreset) && reverbLevel > 0.01f;
        boolean hasMix = mixBassDb < -0.2f || mixLpfHz < 20000f;

        ByteBuffer out = replaceOutputBuffer(remaining);

        if (!has8d && !hasWidth && !hasDjFilter && !hasBass && !hasReverb && !hasMix) {
            out.put(inputBuffer);
            out.flip();
            return;
        }

        updateCoefficientsIfNeeded(bassBoost, bassPunch, djFilter, mixBassDb, mixLpfHz);

        final int frames = remaining / 4;
        final float sr = (float) sampleRate;

        // Sub-bass crossover (~120Hz) & side HPF (~140Hz) 1-pole alphas
        final float alphaSub = (float) (1.0 - Math.exp(-TWO_PI * 120.0 / sr));
        final float rcSide = 1.0f / (TWO_PI * 140.0f);
        final float alphaSideHp = rcSide / (rcSide + 1.0f / sr);
        final int haasDelaySamples = Math.min(HAAS_CAP - 2, Math.max(1, Math.round(0.012f * sr)));
        final float haasMix = stereoWidth > 1.25f ? (stereoWidth - 1.25f) * 0.35f : 0f;
        final float sideDirect = Math.min(1.5f, stereoWidth);

        // Bass warmth & compensation
        final float bassAmt = Math.min(1.0f, bassBoost + (bassPunch ? 0.35f : 0f));
        final float warmthWet = Math.min(0.22f, bassBoost * 0.14f + (bassPunch ? 0.08f : 0f));
        final float warmthDry = (float) Math.sqrt(Math.max(0.5f, 1.0f - warmthWet * 0.5f));
        final float subDb = bassBoost * 6.5f + (bassPunch ? 2.5f : 0f);
        final float punchDb = bassBoost * 4.2f + (bassPunch ? 3.0f : 0f);
        final float totalLowDb = Math.max(subDb, punchDb);
        final float bassComp = totalLowDb > 0f ? (float) Math.pow(10.0, -Math.min(4.0, totalLowDb * 0.34) / 20.0) : 1.0f;

        // 8D orbit angular step per sample
        double omega = 0.0;
        final boolean isEar2Ear = "ear2ear".equals(orbitMode);
        if ("ear2ear".equals(orbitMode)) omega = TWO_PI / (6.4 * sr);
        else if ("slow".equals(orbitMode)) omega = TWO_PI / (16.0 * sr);
        else if ("club".equals(orbitMode)) omega = TWO_PI / (10.0 * sr);
        else if ("fast".equals(orbitMode)) omega = TWO_PI / (5.0 * sr);
        else if ("manual".equals(orbitMode)) {
            orbitPhase = SpatialDspEngine.manualAngleRad;
            orbitSin = Math.sin(orbitPhase);
            orbitCos = Math.cos(orbitPhase);
        }
        final double stepSin = omega > 0.0 ? Math.sin(omega) : 0.0;
        final double stepCos = omega > 0.0 ? Math.cos(omega) : 1.0;
        final float earIntensityScale = 2.55f * orbitIntensity;
        final float maxItdSamples =
            (isEar2Ear ? 0.00095f : 0.00065f) * Math.min(1.35f, orbitIntensity) * sr;
        final float bleed = Math.max(
            isEar2Ear ? 0.004f : 0.03f,
            (isEar2Ear ? 0.008f : 0.14f) / Math.max(0.75f, orbitIntensity)
        );
        final float crossGlue = isEar2Ear ? 0.0f : 0.08f;
        if (has8d) updateOcclusionAlphaTable((int) sr);

        // Reverb parameters (keep Ear-to-Ear crisp & intimate rather than hall-washed)
        float revFeedback = 0.72f;
        float revDamp = 0.25f;
        float revWet = 0f;
        if (hasReverb) {
            revWet = reverbLevel;
            if ("studio".equals(reverbPreset)) { revFeedback = 0.68f; revDamp = 0.36f; }
            else if ("club".equals(reverbPreset)) { revFeedback = 0.80f; revDamp = 0.22f; }
            else if ("arena".equals(reverbPreset)) { revFeedback = 0.86f; revDamp = 0.14f; }
        } else if (has8d) {
            if (isEar2Ear) {
                revFeedback = 0.56f;
                revDamp = 0.45f;
                revWet = 0.03f;
            } else {
                revFeedback = 0.73f;
                revDamp = 0.28f;
                revWet = 0.14f;
            }
        }
        final float revDry = (float) Math.sqrt(Math.max(0.4f, 1.0f - revWet * 0.65f));

        for (int f = 0; f < frames; f++) {
            float l = inputBuffer.getShort() * INV_32768;
            float r = inputBuffer.getShort() * INV_32768;

            // 1. Per-deck AutoMix filters
            if (mixBassDb < -0.2f) {
                l = biquad(l, cMixBass, stMixBassL);
                r = biquad(r, cMixBass, stMixBassR);
            }
            if (mixLpfHz < 20000f) {
                l = biquad(l, cMixLpf, stMixLpfL);
                r = biquad(r, cMixLpf, stMixLpfR);
            }

            // 2. DJ Resonance Filter Sweep
            if (hasDjFilter) {
                l = biquad(l, cDj, stDjL);
                r = biquad(r, cDj, stDjR);
            }

            // 3. Club Sub-Bass Boost + Punch + Warmth + Subsonic HPF
            if (hasBass) {
                l = biquad(l, cHpf, stHpfL);
                r = biquad(r, cHpf, stHpfR);
                l = biquad(l, cSub, stSubL);
                r = biquad(r, cSub, stSubR);
                l = biquad(l, cPunch, stPunchL);
                r = biquad(r, cPunch, stPunchR);
                l = biquad(l, cDip, stDipL);
                r = biquad(r, cDip, stDipR);
                if (warmthWet > 0.005f) {
                    float drive = 1.0f + bassAmt * 1.15f;
                    float satL = (float) Math.tanh(l * drive);
                    float satR = (float) Math.tanh(r * drive);
                    l = (l * warmthDry + satL * warmthWet) * bassComp;
                    r = (r * warmthDry + satR * warmthWet) * bassComp;
                } else {
                    l *= bassComp;
                    r *= bassComp;
                }
            }

            // 4. Mid/Side Stereo Expander
            if (hasWidth) {
                float mid = (l + r) * 0.5f;
                float side = (l - r) * 0.5f;
                float sideHp = alphaSideHp * (sideHpState + side - sidePrevIn);
                sidePrevIn = side;
                sideHpState = sideHp;

                haasBuf[haasIdx] = sideHp;
                int readIdx = (haasIdx - haasDelaySamples + HAAS_CAP) % HAAS_CAP;
                float sideOut = sideHp * sideDirect + haasBuf[readIdx] * haasMix;
                haasIdx = (haasIdx + 1) % HAAS_CAP;

                l = mid + sideOut;
                r = mid - sideOut;
            }

            // 5. True Ear-to-Ear & Circular 8D Spatializer
            if (has8d) {
                if (omega > 0.0) {
                    double nextSin = orbitSin * stepCos + orbitCos * stepSin;
                    double nextCos = orbitCos * stepCos - orbitSin * stepSin;
                    orbitSin = nextSin;
                    orbitCos = nextCos;
                    if ((f & 255) == 255) {
                        double norm = 1.0 / Math.sqrt(orbitSin * orbitSin + orbitCos * orbitCos);
                        orbitSin *= norm;
                        orbitCos *= norm;
                    }
                }
                float rawP = (float) orbitSin;
                float rear = (float) orbitCos;
                float P;
                if (isEar2Ear) {
                    // Rational tanh approximation preserves the original easing
                    // without calling an expensive transcendental per sample.
                    float x = rawP * earIntensityScale;
                    float x2 = x * x;
                    float tanhApprox = x * (27f + x2) / (27f + 9f * x2);
                    P = clamp(tanhApprox / 0.9879f, -1f, 1f);
                } else {
                    P = clamp(rawP * Math.min(1.25f, orbitIntensity), -1f, 1f);
                }
                float B = isEar2Ear ? 0f : Math.max(0f, -rear);

                // Split <120Hz mono sub-bass anchor vs spatial highs
                subLpL += alphaSub * (l - subLpL);
                subLpR += alphaSub * (r - subLpR);
                float subMono = (subLpL + subLpR) * 0.5f;
                float hiL = l - subLpL;
                float hiR = r - subLpR;

                // Dynamic ITD micro-delay (up to 0.95ms in ear2ear, 0.65ms in circular)
                itdBufL[itdIdx] = hiL;
                itdBufR[itdIdx] = hiR;
                float delaySamplesL = P > 0f ? (P * maxItdSamples) : 0f;
                float delaySamplesR = P < 0f ? (-P * maxItdSamples) : 0f;
                float dL = readFrac(itdBufL, itdIdx, delaySamplesL);
                float dR = readFrac(itdBufR, itdIdx, delaySamplesR);
                itdIdx = (itdIdx + 1) % ITD_CAP;

                // Rear Head/Pinna Shadowing Occlusion LPF (circular only; ear2ear stays bright)
                float alphaOcc = occlusionAlpha(B);
                occLpL += alphaOcc * (dL - occLpL);
                occLpR += alphaOcc * (dR - occLpR);

                float srcL = occLpL;
                float srcR = occLpR;
                if (isEar2Ear) {
                    // Fold opposite stereo instruments into the active ear near extremes for full ear-to-ear sweep
                    float absP = Math.abs(P);
                    float fold = absP * absP * 0.72f;
                    float focusedMono = (occLpL + occLpR) * 0.56f;
                    srcL = occLpL * (1f - fold) + focusedMono * fold;
                    srcR = occLpR * (1f - fold) + focusedMono * fold;
                }

                // Dynamic ILD ear steering (ultra-tight opposite-ear cancellation in ear2ear)
                int panIndex = Math.max(0, Math.min(PAN_TABLE_SIZE,
                    Math.round((P + 1f) * 0.5f * PAN_TABLE_SIZE)));
                float cosPan = isEar2Ear ? PAN_LEFT_EAR[panIndex] : PAN_LEFT[panIndex];
                float sinPan = isEar2Ear ? PAN_RIGHT_EAR[panIndex] : PAN_RIGHT[panIndex];
                float gainL = bleed + (1.0f - bleed) * cosPan;
                float gainR = bleed + (1.0f - bleed) * sinPan;

                // Grounded sub-bass anchor drops slightly at extreme ear2ear hold to heighten lateral sensation
                float subAnchor = isEar2Ear ? (subMono * (1.0f - 0.35f * Math.abs(P))) : subMono;
                l = subAnchor + srcL * gainL + srcR * (crossGlue * gainL);
                r = subAnchor + srcR * gainR + srcL * (crossGlue * gainR);
            }

            // 6. Schroeder Room Reverb (Studio / Club / Arena or subtle 8D room aura)
            if (revWet > 0.005f && combL != null) {
                float accL = 0f, accR = 0f;
                for (int c = 0; c < 4; c++) {
                    float[] bufL = combL[c];
                    int iL = combIdxL[c];
                    float yL = bufL[iL];
                    combLpL[c] = yL * (1f - revDamp) + combLpL[c] * revDamp;
                    bufL[iL] = l * 0.25f + combLpL[c] * revFeedback;
                    combIdxL[c] = (iL + 1) % bufL.length;
                    accL += yL;

                    float[] bufR = combR[c];
                    int iR = combIdxR[c];
                    float yR = bufR[iR];
                    combLpR[c] = yR * (1f - revDamp) + combLpR[c] * revDamp;
                    bufR[iR] = r * 0.25f + combLpR[c] * revFeedback;
                    combIdxR[c] = (iR + 1) % bufR.length;
                    accR += yR;
                }
                l = l * revDry + (accL * 0.25f) * revWet;
                r = r * revDry + (accR * 0.25f) * revWet;
            }

            // 7. Soft-knee output limiter
            if (Math.abs(l) > 0.92f) l = 0.92f * Math.signum(l) + 0.08f * (float) Math.tanh((l - 0.92f * Math.signum(l)) * 3.5f);
            if (Math.abs(r) > 0.92f) r = 0.92f * Math.signum(r) + 0.08f * (float) Math.tanh((r - 0.92f * Math.signum(r)) * 3.5f);

            int sL = Math.max(-32768, Math.min(32767, Math.round(l * 32767.0f)));
            int sR = Math.max(-32768, Math.min(32767, Math.round(r * 32767.0f)));
            out.putShort((short) sL);
            out.putShort((short) sR);
        }

        if (has8d && omega > 0.0) {
            orbitPhase = (orbitPhase + omega * frames) % TWO_PI;
            SpatialDspEngine.currentAzimuthRad = (float) orbitPhase;
        }
        out.flip();
    }

    private void updateOcclusionAlphaTable(int sr) {
        if (occAlphaSampleRate == sr) return;
        for (int i = 0; i <= OCC_ALPHA_TABLE_SIZE; i++) {
            float rear = i / (float) OCC_ALPHA_TABLE_SIZE;
            float hz = Math.max(4200f, 20000f - rear * 15800f);
            occAlphaTable[i] = (float) (1.0 - Math.exp(-TWO_PI * hz / sr));
        }
        occAlphaSampleRate = sr;
    }

    private float occlusionAlpha(float rear) {
        float at = Math.max(0f, Math.min(1f, rear)) * OCC_ALPHA_TABLE_SIZE;
        int index = Math.min(OCC_ALPHA_TABLE_SIZE - 1, (int) at);
        float fraction = at - index;
        return occAlphaTable[index] +
            (occAlphaTable[index + 1] - occAlphaTable[index]) * fraction;
    }

    private float readFrac(float[] buf, int writeIdx, float delaySamples) {
        int d0 = (int) delaySamples;
        float frac = delaySamples - d0;
        int idx0 = (writeIdx - d0 + ITD_CAP) % ITD_CAP;
        int idx1 = (writeIdx - d0 - 1 + ITD_CAP) % ITD_CAP;
        return buf[idx0] * (1f - frac) + buf[idx1] * frac;
    }

    private static float biquad(float x, float[] c, float[] st) {
        float y = c[0] * x + c[1] * st[0] + c[2] * st[1] - c[3] * st[2] - c[4] * st[3];
        st[1] = st[0];
        st[0] = x;
        st[3] = st[2];
        st[2] = y;
        return y;
    }

    private void updateCoefficientsIfNeeded(float bassBoost, boolean bassPunch, float djFilter, float mixBassDb, float mixLpfHz) {
        if (lastSr != sampleRate) {
            lastSr = sampleRate;
            computeHpf(cHpf, 34f, 0.707f, sampleRate);
            lastBassBoost = -1f;
            lastDjFilter = 99f;
            lastMixBassDb = 99f;
            lastMixLpfHz = -1f;
        }
        if (bassBoost != lastBassBoost || bassPunch != lastBassPunch) {
            lastBassBoost = bassBoost;
            lastBassPunch = bassPunch;
            float punch = bassPunch ? 1f : 0f;
            float subDb = bassBoost * 6.5f + punch * 2.5f;
            float punchDb = bassBoost * 4.2f + punch * 3.0f;
            float dipDb = -(bassBoost * 1.4f + punch * 0.8f);
            computePeaking(cSub, 62f, 0.95f, subDb, sampleRate);
            computePeaking(cPunch, 105f, 1.15f, punchDb, sampleRate);
            computePeaking(cDip, 260f, 1.2f, dipDb, sampleRate);
        }
        if (Math.abs(djFilter - lastDjFilter) > 0.005f) {
            lastDjFilter = djFilter;
            if (Math.abs(djFilter) < 0.03f) {
                cDj[0] = 1f; cDj[1] = 0f; cDj[2] = 0f; cDj[3] = 0f; cDj[4] = 0f;
            } else if (djFilter < 0f) {
                float prog = 1f + djFilter;
                float freq = 250f + (float) Math.pow(prog, 2.4) * 18500f;
                float q = 1.1f + (-djFilter) * 2.4f;
                computeLpf(cDj, freq, q, sampleRate);
            } else {
                float freq = 25f + (float) Math.pow(djFilter, 2.0) * 5200f;
                float q = 1.1f + djFilter * 2.4f;
                computeHpf(cDj, freq, q, sampleRate);
            }
        }
        if (Math.abs(mixBassDb - lastMixBassDb) > 0.05f) {
            lastMixBassDb = mixBassDb;
            computeLowShelf(cMixBass, 200f, 0.707f, mixBassDb, sampleRate);
        }
        if (Math.abs(mixLpfHz - lastMixLpfHz) > 5f) {
            lastMixLpfHz = mixLpfHz;
            if (mixLpfHz >= 20000f) {
                cMixLpf[0] = 1f; cMixLpf[1] = 0f; cMixLpf[2] = 0f; cMixLpf[3] = 0f; cMixLpf[4] = 0f;
            } else {
                computeLpf(cMixLpf, mixLpfHz, 0.707f, sampleRate);
            }
        }
    }

    private static float clamp(float v, float lo, float hi) {
        return Math.max(lo, Math.min(hi, v));
    }

    private static void computePeaking(float[] c, float freq, float q, float gainDb, int sr) {
        if (Math.abs(gainDb) < 0.02f) {
            c[0] = 1f; c[1] = 0f; c[2] = 0f; c[3] = 0f; c[4] = 0f;
            return;
        }
        double a = Math.pow(10.0, gainDb / 40.0);
        double w0 = 2.0 * Math.PI * Math.min(freq, sr * 0.45) / sr;
        double alpha = Math.sin(w0) / (2.0 * q);
        double cosW0 = Math.cos(w0);
        double b0 = 1.0 + alpha * a;
        double b1 = -2.0 * cosW0;
        double b2 = 1.0 - alpha * a;
        double a0 = 1.0 + alpha / a;
        double a1 = -2.0 * cosW0;
        double a2 = 1.0 - alpha / a;
        c[0] = (float) (b0 / a0); c[1] = (float) (b1 / a0); c[2] = (float) (b2 / a0);
        c[3] = (float) (a1 / a0); c[4] = (float) (a2 / a0);
    }

    private static void computeLowShelf(float[] c, float freq, float q, float gainDb, int sr) {
        if (Math.abs(gainDb) < 0.02f) {
            c[0] = 1f; c[1] = 0f; c[2] = 0f; c[3] = 0f; c[4] = 0f;
            return;
        }
        double a = Math.pow(10.0, gainDb / 40.0);
        double w0 = 2.0 * Math.PI * Math.min(freq, sr * 0.45) / sr;
        double cosW0 = Math.cos(w0);
        double alpha = Math.sin(w0) / (2.0 * q);
        double twoSqrtAAlpha = 2.0 * Math.sqrt(a) * alpha;
        double b0 = a * ((a + 1.0) - (a - 1.0) * cosW0 + twoSqrtAAlpha);
        double b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cosW0);
        double b2 = a * ((a + 1.0) - (a - 1.0) * cosW0 - twoSqrtAAlpha);
        double a0 = (a + 1.0) + (a - 1.0) * cosW0 + twoSqrtAAlpha;
        double a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cosW0);
        double a2 = (a + 1.0) + (a - 1.0) * cosW0 - twoSqrtAAlpha;
        c[0] = (float) (b0 / a0); c[1] = (float) (b1 / a0); c[2] = (float) (b2 / a0);
        c[3] = (float) (a1 / a0); c[4] = (float) (a2 / a0);
    }

    private static void computeLpf(float[] c, float freq, float q, int sr) {
        double w0 = 2.0 * Math.PI * Math.max(40.0, Math.min(freq, sr * 0.45)) / sr;
        double cosW0 = Math.cos(w0);
        double alpha = Math.sin(w0) / (2.0 * q);
        double b0 = (1.0 - cosW0) * 0.5;
        double b1 = 1.0 - cosW0;
        double b2 = (1.0 - cosW0) * 0.5;
        double a0 = 1.0 + alpha;
        double a1 = -2.0 * cosW0;
        double a2 = 1.0 - alpha;
        c[0] = (float) (b0 / a0); c[1] = (float) (b1 / a0); c[2] = (float) (b2 / a0);
        c[3] = (float) (a1 / a0); c[4] = (float) (a2 / a0);
    }

    private static void computeHpf(float[] c, float freq, float q, int sr) {
        double w0 = 2.0 * Math.PI * Math.max(20.0, Math.min(freq, sr * 0.45)) / sr;
        double cosW0 = Math.cos(w0);
        double alpha = Math.sin(w0) / (2.0 * q);
        double b0 = (1.0 + cosW0) * 0.5;
        double b1 = -(1.0 + cosW0);
        double b2 = (1.0 + cosW0) * 0.5;
        double a0 = 1.0 + alpha;
        double a1 = -2.0 * cosW0;
        double a2 = 1.0 - alpha;
        c[0] = (float) (b0 / a0); c[1] = (float) (b1 / a0); c[2] = (float) (b2 / a0);
        c[3] = (float) (a1 / a0); c[4] = (float) (a2 / a0);
    }
}
