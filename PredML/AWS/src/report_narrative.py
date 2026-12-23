from __future__ import annotations

import json
import re
from typing import Any


class ReportNarrativeError(ValueError):
    """Raised when Bedrock returns a response that cannot be used in a report."""


def _validate_narrative(value: object) -> dict[str, str | list[str]]:
    expected_fields = {
        "executive_summary",
        "trend_assessment",
        "management_attention",
        "recommended_actions",
        "assumptions_and_caveats",
    }
    if not isinstance(value, dict) or set(value) != expected_fields:
        raise ReportNarrativeError("Bedrock returned an invalid narrative structure.")

    narrative: dict[str, str | list[str]] = {}
    for field in ("executive_summary", "trend_assessment"):
        text = value[field]
        if not isinstance(text, str) or not text.strip() or len(text) > 600:
            raise ReportNarrativeError(f"Bedrock returned an invalid {field} field.")
        narrative[field] = text.strip()

    for field in ("management_attention", "recommended_actions", "assumptions_and_caveats"):
        items = value[field]
        if (
            not isinstance(items, list)
            or len(items) > 3
            or any(not isinstance(item, str) or not item.strip() or len(item) > 300 for item in items)
        ):
            raise ReportNarrativeError(f"Bedrock returned an invalid {field} field.")
        narrative[field] = [item.strip() for item in items]

    if any(re.search(r"\d", text) for text in _narrative_text(narrative)):
        raise ReportNarrativeError("Bedrock narrative included unverified numeric claims.")
    return narrative


def _narrative_text(narrative: dict[str, str | list[str]]) -> list[str]:
    text: list[str] = []
    for value in narrative.values():
        text.extend(value if isinstance(value, list) else [value])
    return text


def invoke_report_narrative(
    metrics: dict[str, Any],
    *,
    client: Any,
    model_id: str,
) -> tuple[dict[str, str | list[str]], int | None, int | None]:
    """Request grounded business narrative and return its validated text and token use."""
    prompt = (
        "You are a business reporting assistant for a cost forecasting application. "
        "Use only the supplied verified forecast metrics. Do not calculate values or "
        "invent facts. Do not include any digits or numeric claims in your response; "
        "the report displays verified figures separately. Return valid JSON only with "
        "exactly these fields: executive_summary (string), trend_assessment (string), "
        "management_attention (array of up to three strings), recommended_actions "
        "(array of up to three strings), assumptions_and_caveats (array of up to "
        "three strings). Keep each string concise. Metrics: "
        f"{json.dumps(metrics, ensure_ascii=True)}"
    )
    try:
        response = client.invoke_model(
            modelId=model_id,
            contentType="application/json",
            accept="application/json",
            body=json.dumps(
                {
                    "messages": [
                        {
                            "role": "user",
                            "content": [{"text": prompt}],
                        }
                    ],
                    "inferenceConfig": {
                        "maxTokens": 700,
                        "temperature": 0.2,
                        "topP": 0.9,
                    },
                }
            ),
        )
        response_body = json.loads(response["body"].read())
        response_text = response_body["output"]["message"]["content"][0]["text"]
        narrative = _validate_narrative(json.loads(response_text))
    except ReportNarrativeError:
        raise
    except (KeyError, IndexError, TypeError, UnicodeDecodeError, json.JSONDecodeError) as error:
        raise ReportNarrativeError("Bedrock returned an invalid response.") from error

    usage = response_body.get("usage", {})
    if not isinstance(usage, dict):
        raise ReportNarrativeError("Bedrock returned invalid token usage metadata.")
    input_tokens = usage.get("inputTokens")
    output_tokens = usage.get("outputTokens")
    return (
        narrative,
        input_tokens if isinstance(input_tokens, int) else None,
        output_tokens if isinstance(output_tokens, int) else None,
    )
