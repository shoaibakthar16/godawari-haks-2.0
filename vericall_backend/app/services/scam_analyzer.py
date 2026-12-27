import re
from typing import Any

# Weighted scam keyword categories (English + regional Nepal/South Asia cues)
SCAM_CATEGORIES: dict[str, tuple[float, list[str]]] = {
    "credentials_otp": (
        0.45,
        [
            "otp", "one time password", "verification code", "pin", "cvv",
            "password", "passcode", "security code", "share the code", "mpin",
        ],
    ),
    "urgency_threat": (
        0.25,
        [
            "urgent", "immediately", "right now", "account blocked", "temporarily blocked",
            "suspended", "unusual activity", "police", "arrest", "legal action",
            "last warning", "expire today", "deactivated", "freeze your account",
            "next few minutes", "protect your money",
        ],
    ),
    "money_transfer": (
        0.30,
        [
            "send money", "transfer", "wire", "bank account", "gift card",
            "crypto", "bitcoin", "esewa", "khalti", "ime pay", "qr code",
            "refund", "processing fee", "kyc update", "confirm your account details",
        ],
    ),
    "impersonation": (
        0.20,
        [
            "this is your boss", "ceo", "bank officer", "security department",
            "routine security check", "customer care", "it support",
            "lost my phone", "new number", "lottery", "winner",
            "congratulations", "prize",
        ],
    ),
}


def analyze_scam_text(text: str) -> dict[str, Any]:
    """Score transcribed speech for social-engineering scam intent (0.0 - 1.0)."""
    if not text or not text.strip():
        return {"scam_probability": 0.0, "matched_phrases": [], "categories": []}

    lower = text.lower()
    total_score = 0.0
    matched_phrases: list[str] = []
    categories: list[str] = []

    for category, (weight, phrases) in SCAM_CATEGORIES.items():
        hits = []
        for phrase in phrases:
            pattern = r"\b" + re.escape(phrase) + r"\b"
            if re.search(pattern, lower):
                hits.append(phrase)
        if hits:
            categories.append(category)
            matched_phrases.extend(hits)
            # Small bonus for multiple hits in the same category
            total_score += weight + min(0.15, 0.05 * (len(hits) - 1))

    probability = min(1.0, total_score)
    return {
        "scam_probability": round(probability, 4),
        "matched_phrases": sorted(set(matched_phrases)),
        "categories": categories,
    }
