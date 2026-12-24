# Shikoku Metan (0.vvm): 0=Sweet, 2=Normal, 4=Sexy, 6=Tsuntsun
# Tuple: (style_id, speed_scale, pitch_scale, intonation_scale, volume_scale)
MOOD_PROSODY = {
    "happy":     (0, 1.06,  0.01, 1.32, 1.05),  # Ceria / Genki natural
    "cute":      (0, 1.02,  0.02, 1.28, 1.02),  # Manja / Imut
    "tease":     (0, 1.05,  0.01, 1.32, 1.05),  # Usil / Mengejek
    "shy":       (0, 1.00,  0.01, 1.22, 0.98),  # Malu-malu / Tsundere
    "plead":     (0, 0.92,  0.02, 1.22, 0.94),  # Merengek / Memohon
    "angry":     (6, 1.12,  0.02, 1.38, 1.12),  # Meledak / Membentak
    "surprised": (6, 1.12,  0.02, 1.40, 1.10),  # Kaget / Panik
    "sad":       (0, 0.86, -0.02, 0.80, 0.90),  # Murung / Kecewa
    "scared":    (0, 0.94,  0.01, 1.05, 0.90),  # Takut / Cemas
    "sleepy":    (0, 0.82, -0.03, 0.68, 0.86),  # Mengantuk / Malas
    "flat":      (2, 0.98, -0.01, 0.45, 0.92),  # Datar / Kuudere
    "serious":   (4, 0.96, -0.02, 1.05, 1.02),  # Serius / Tegas
    "whisper":   (4, 0.94,  0.00, 0.72, 0.75),  # Berbisik / Rahasia
    "cynical":   (6, 0.94, -0.01, 1.00, 0.92),  # Sinis / Jijik
    "relaxed":   (0, 0.96,  0.00, 1.18, 0.98),  # Santai / Hangat
}


def shape_mora_contour(q, mood: str) -> None:
    phrases = getattr(q, "accent_phrases", None)
    if not phrases:
        return
    # Gentle Paimon bounce (log-F0 scale: +2-3% keeps vocoder clean)
    bounce = 1.025 if mood in ("happy", "angry", "surprised", "tease") else (1.015 if mood in ("cute", "plead", "shy", "relaxed") else 1.0)
    if bounce > 1.0:
        for ap in phrases:
            moras = getattr(ap, "moras", None) or []
            acc = getattr(ap, "accent", 0)
            if 1 <= acc <= len(moras) and getattr(moras[acc - 1], "pitch", 0.0) > 0.0:
                moras[acc - 1].pitch *= bounce
            if getattr(ap, "pause_mora", None) and moras and getattr(moras[-1], "vowel_length", 0.0) > 0.0:
                moras[-1].vowel_length *= 1.08

    last_moras = [m for m in phrases[-1].moras if getattr(m, "pitch", 0.0) > 0.0]
    if mood in ("happy", "cute", "tease", "angry", "surprised", "plead"):
        if last_moras:
            last_moras[-1].pitch *= 1.02
            if getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
                last_moras[-1].vowel_length *= 1.18 if mood in ("plead", "cute") else 1.08
    elif mood == "sad":
        if hasattr(q, "pause_length_scale"):
            q.pause_length_scale = 1.20
        for m, sc in zip(last_moras[-3:], [0.96, 0.91, 0.86][-len(last_moras[-3:]):]):
            m.pitch *= sc
        if last_moras and getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
            last_moras[-1].vowel_length *= 1.25
    elif mood == "sleepy":
        if hasattr(q, "pause_length_scale"):
            q.pause_length_scale = 1.25
        if last_moras:
            last_moras[-1].pitch *= 0.92
            if getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
                last_moras[-1].vowel_length *= 1.45
    elif mood in ("serious", "cynical"):
        for m, sc in zip(last_moras[-2:], [0.95, 0.90][-len(last_moras[-2:]):]):
            m.pitch *= sc
