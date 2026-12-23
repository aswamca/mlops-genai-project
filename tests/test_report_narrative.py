import importlib.util
import io
import json
from pathlib import Path

import pytest


def _load_report_narrative():
    source = (
        Path(__file__).parent.parent
        / "PredML"
        / "AWS"
        / "src"
        / "report_narrative.py"
    )
    spec = importlib.util.spec_from_file_location("report_narrative", source)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class FakeBedrockClient:
    def __init__(self, narrative):
        self.narrative = narrative
        self.request = None

    def invoke_model(self, **request):
        self.request = request
        body = {
            "output": {
                "message": {
                    "content": [{"text": json.dumps(self.narrative)}],
                },
            },
            "usage": {"inputTokens": 91, "outputTokens": 37},
        }
        return {"body": io.BytesIO(json.dumps(body).encode("utf-8"))}


def _narrative():
    return {
        "executive_summary": "Forecast spending remains consistent.",
        "trend_assessment": "The closing periods show a gradual increase.",
        "management_attention": ["Review the rising cost pattern."],
        "recommended_actions": ["Monitor supplier commitments."],
        "assumptions_and_caveats": ["Forecasts depend on recent historical patterns."],
    }


def test_bedrock_narrative_success_requires_validated_response():
    report_module = _load_report_narrative()
    client = FakeBedrockClient(_narrative())

    narrative, input_tokens, output_tokens = report_module.invoke_report_narrative(
        {"forecast_total": 150.0},
        client=client,
        model_id="amazon.nova-lite-v1:0",
    )

    assert narrative["executive_summary"] == "Forecast spending remains consistent."
    assert input_tokens == 91
    assert output_tokens == 37
    assert client.request["modelId"] == "amazon.nova-lite-v1:0"


def test_bedrock_rejects_unverified_numeric_claims():
    report_module = _load_report_narrative()
    narrative = _narrative()
    narrative["executive_summary"] = "Costs will rise by 20 percent."
    client = FakeBedrockClient(narrative)

    with pytest.raises(report_module.ReportNarrativeError, match="numeric claims"):
        report_module.invoke_report_narrative(
            {"forecast_total": 150.0},
            client=client,
            model_id="amazon.nova-lite-v1:0",
        )
