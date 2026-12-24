# Zundamon (0.vvm): 1=Sweet (あまあま), 3=Normal, 7=Tsuntsun (ツンツン) | Kasukabe Tsumugi: 8=Normal
# Tuple: (style_id, speed_scale, pitch_scale, intonation_scale, volume_scale)
MOOD_PROSODY = {
    "happy":     (1, 1.18,  0.08, 1.50, 1.05),  # Ceria / Genki Paimon
    "cute":      (1, 1.15,  0.09, 1.48, 1.02),  # Manja / Imut
    "tease":     (1, 1.20,  0.08, 1.52, 1.05),  # Usil / Mengejek
    "shy":       (1, 1.12,  0.08, 1.40, 1.00),  # Malu-malu / Tsundere
    "plead":     (1, 1.08,  0.09, 1.45, 1.00),  # Merengek / Memohon
    "angry":     (7, 1.24,  0.08, 1.60, 1.10),  # Meledak / Membentak ("Ehe tte nandayo!")
    "surprised": (7, 1.25,  0.09, 1.60, 1.10),  # Kaget / Panik
    "sad":       (1, 0.98,  0.04, 1.05, 0.94),  # Murung / Kecewa
    "scared":    (1, 1.14,  0.08, 1.35, 0.96),  # Takut / Cemas
    "sleepy":    (1, 0.92,  0.03, 0.85, 0.90),  # Mengantuk / Malas
    "flat":      (8, 1.10,  0.10, 0.70, 0.96),  # Datar / Casual (Tsumugi)
    "serious":   (8, 1.12,  0.10, 1.25, 1.02),  # Serius / Tegas (Tsumugi)
    "whisper":   (8, 1.05,  0.08, 0.95, 0.82),  # Berbisik / Rahasia
    "cynical":   (7, 1.14,  0.07, 1.30, 1.00),  # Sinis / Jijik
    "relaxed":   (1, 1.12,  0.07, 1.40, 1.00),  # Santai / Hangat
}


def shape_mora_contour(q, mood: str) -> None:
    phrases = getattr(q, "accent_phrases", None)
    if not phrases:
        return
    # Paimon Bounce: boost accented mora (+0.25) & slightly stretch pre-pause vowels (+12%)
    bounce = 0.28 if mood in ("happy", "angry", "surprised", "tease") else (0.18 if mood in ("cute", "plead", "shy", "relaxed") else 0.0)
    if bounce > 0.0:
        for ap in phrases:
            moras = getattr(ap, "moras", None) or []
            acc = getattr(ap, "accent", 0)
            if 1 <= acc <= len(moras) and getattr(moras[acc - 1], "pitch", 0.0) > 0.0:
                moras[acc - 1].pitch += bounce
            if getattr(ap, "pause_mora", None) and moras and getattr(moras[-1], "vowel_length", 0.0) > 0.0:
                moras[-1].vowel_length *= 1.12

    last_moras = [m for m in phrases[-1].moras if getattr(m, "pitch", 0.0) > 0.0]
    if mood in ("happy", "cute", "tease", "angry", "surprised", "plead"):
        if last_moras:
            last_moras[-1].pitch += 0.22
            if getattr(last_moras[-1], "vowel_length", 0.0) > 0.0:
                last_moras[-1].vowel_length *= 1.25 if mood in ("plead", "cute") else 1.14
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
