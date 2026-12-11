package com.ryanheise.just_audio;

import java.util.concurrent.ConcurrentHashMap;

/**
 * Shared real-time DSP parameter store for My Music's Android Media3 audio pipeline.
 * Updated from MainActivity's MethodChannel and read lock-free on ExoPlayer's audio thread.
 */
public final class SpatialDspEngine {
    public static final class DeckMixState {
        public volatile float bassCutDb = 0.0f;
        public volatile float lpfHz = 22050.0f;
    }

    public static volatile String orbitMode = "off"; // off | ear2ear | slow | club | fast | manual
    public static volatile float orbitIntensity = 1.0f;
    public static volatile float manualAngleRad = 0.0f;
    public static volatile float currentAzimuthRad = 0.0f;

    public static volatile float stereoWidth = 1.0f; // 0.0 .. 2.5
    public static volatile float djFilter = 0.0f;    // -1.0 .. 1.0
    public static volatile boolean bassPunch = false;
    public static volatile float bassBoost = 0.0f;   // 0.0 .. 1.0
    public static volatile String reverbPreset = "off"; // off | studio | club | arena
    public static volatile float reverbLevel = 0.25f;

    private static final ConcurrentHashMap<Integer, DeckMixState> deckStates = new ConcurrentHashMap<>();

    private SpatialDspEngine() {}

    public static void setConfig(
        String mode,
        double intensity,
        double manualAngle,
        double width,
        double filter,
        boolean punch,
        double boost,
        String reverb,
        double revLevel
    ) {
        orbitMode = mode != null ? mode : "off";
        orbitIntensity = (float) Math.max(0.4, Math.min(1.6, intensity));
        manualAngleRad = (float) manualAngle;
        if ("off".equals(orbitMode)) {
            currentAzimuthRad = 0.0f;
        } else if ("manual".equals(orbitMode)) {
            currentAzimuthRad = manualAngleRad;
        }
        stereoWidth = (float) Math.max(0.0, Math.min(2.5, width));
        djFilter = (float) Math.max(-1.0, Math.min(1.0, filter));
        bassPunch = punch;
        bassBoost = (float) Math.max(0.0, Math.min(1.0, boost));
        reverbPreset = reverb != null ? reverb : "off";
        reverbLevel = (float) Math.max(0.0, Math.min(0.6, revLevel));
    }

    public static void setManualAngle(double angleRad) {
        manualAngleRad = (float) angleRad;
        if ("manual".equals(orbitMode)) {
            currentAzimuthRad = manualAngleRad;
        }
    }

    public static void setDeckMixState(int audioSessionId, double bassCutDb, double lpfHz) {
        if (audioSessionId <= 0) return;
        DeckMixState st = deckStates.get(audioSessionId);
        if (st == null) {
            st = new DeckMixState();
            deckStates.put(audioSessionId, st);
        }
        st.bassCutDb = (float) Math.max(-24.0, Math.min(0.0, bassCutDb));
        st.lpfHz = (float) Math.max(300.0, Math.min(22050.0, lpfHz));
    }

    public static void clearDeckMixState(int audioSessionId) {
        if (audioSessionId > 0) {
            deckStates.remove(audioSessionId);
        }
    }

    public static DeckMixState getDeckMixState(int audioSessionId) {
        return audioSessionId > 0 ? deckStates.get(audioSessionId) : null;
    }

    public static float getCurrentAzimuthRad() {
        return currentAzimuthRad;
    }
}
