# Shikoku Metan (0.vvm): 0=Sweet, 2=Normal, 4=Sexy, 6=Tsuntsun
# Tuple: (style_id, speed_scale, pitch_scale, intonation_scale, volume_scale)
MOOD_PROSODY = {
    "happy":     (0, 1.04,  0.02, 1.35, 1.08),  # Ceria / Genki natural
    "cute":      (0, 1.00,  0.03, 1.30, 1.02),  # Manja / Imut (Kawaii)
    "tease":     (0, 1.03,  0.02, 1.35, 1.05),  # Usil / Mengejek
    "shy":       (0, 1.00,  0.02, 1.25, 0.98),  # Malu-malu (Tsundere / Dere)
    "plead":     (0, 0.88,  0.02, 1.20, 0.90),  # Merengek / Memohon
    "angry":     (6, 1.12,  0.04, 1.48, 1.25),  # Meledak / Membentak
    "surprised": (6, 1.14,  0.05, 1.55, 1.16),  # Kaget / Panik
    "sad":       (0, 0.82, -0.03, 0.72, 0.86),  # Murung / Kecewa / Menahan Tangis
    "scared":    (0, 0.90,  0.02, 0.98, 0.86),  # Takut / Cemas
    "sleepy":    (0, 0.78, -0.04, 0.58, 0.84),  # Mengantuk / Malas
    "flat":      (2, 0.96, -0.02, 0.25, 0.90),  # Datar / Robotik (Kuudere)
    "serious":   (4, 0.94, -0.04, 1.02, 1.05),  # Serius / Berwibawa
    "whisper":   (4, 0.94,  0.00, 0.68, 0.70),  # Berbisik / Rahasia
    "cynical":   (6, 0.90, -0.01, 0.92, 0.88),  # Sinis / Jijik
    "relaxed":   (0, 0.92, -0.01, 1.18, 0.96),  # Santai / Hangat
}


def shape_mora_contour(q, mood: str) -> None:
    phrases = getattr(q, "accent_phrases", None)
    if not phrases:
        return
    if hasattr(q, "pause_length_scale") and mood not in ("angry", "surprised", "flat"):
        q.pause_length_scale = 1.08
    last_moras = [m for m in phrases[-1].moras if getattr(m, "pitch", 0.0) > 0.0]
    if mood == "angry":
        for ap in phrases:
            moras = [m for m in ap.moras if getattr(m, "pitch", 0.0) > 0.0]
            if len(moras) >= 2:
                moras[0].pitch *= 1.06
                moras[-1].pitch *= 0.88
    elif mood == "sad":
        if hasattr(q, "pause_length_scale"):
            q.pause_length_scale = 1.25
        tail = last_moras[-3:]
        for m, sc in zip(tail, [0.96, 0.91, 0.85][-len(tail):]):
            m.pitch *= sc
        if last_moras and getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
            last_moras[-1].vowel_length *= 1.30
    elif mood == "plead":
        if len(last_moras) >= 2:
            last_moras[len(last_moras) // 2].pitch *= 0.95
        if last_moras:
            last_moras[-1].pitch *= 1.05
            if getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
                last_moras[-1].vowel_length *= 1.50
    elif mood == "happy":
        if last_moras:
            last_moras[-1].pitch *= 1.04
    elif mood == "cute":
        if last_moras and getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
            last_moras[-1].vowel_length *= 1.35
    elif mood == "tease":
        for ap in phrases:
            moras = [m for m in ap.moras if getattr(m, "pitch", 0.0) > 0.0]
            if len(moras) >= 3:
                moras[len(moras) // 2].pitch *= 1.06
    elif mood == "scared":
        if hasattr(q, "pause_length_scale"):
            q.pause_length_scale = 1.20
        if last_moras:
            last_moras[-1].pitch *= 1.03
    elif mood == "sleepy":
        if hasattr(q, "pause_length_scale"):
            q.pause_length_scale = 1.30
        if last_moras:
            last_moras[-1].pitch *= 0.92
            if getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
                last_moras[-1].vowel_length *= 1.60
    elif mood in ("serious", "cynical"):
        tail = last_moras[-2:]
        for m, sc in zip(tail, [0.93, 0.86][-len(tail):]):
            m.pitch *= sc
