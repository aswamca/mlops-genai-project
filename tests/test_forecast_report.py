import importlib.util
from pathlib import Path


def _load_forecast_report():
    source = (
        Path(__file__).parent.parent
        / "PredML"
        / "AWS"
        / "src"
        / "forecast_report.py"
    )
    spec = importlib.util.spec_from_file_location("forecast_report", source)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_report_aggregates_product_region_rows_by_period():
    report_module = _load_forecast_report()
    rows = [
        {"label": "2026-01-03", "predicted_cost": 20, "product_id": "P1", "region": "NA"},
        {"label": "2026-01-01", "predicted_cost": 4, "product_id": "P1", "region": "NA"},
        {"label": "2026-01-05", "predicted_cost": 30, "product_id": "P1", "region": "NA"},
        {"label": "2026-01-02", "predicted_cost": 8, "product_id": "P1", "region": "NA"},
        {"label": "2026-01-04", "predicted_cost": 24, "product_id": "P1", "region": "NA"},
        {"label": "2026-01-01", "predicted_cost": 6, "product_id": "P2", "region": "EU"},
        {"label": "2026-01-02", "predicted_cost": 12, "product_id": "P2", "region": "EU"},
        {"label": "2026-01-03", "predicted_cost": 10, "product_id": "P2", "region": "EU"},
        {"label": "2026-01-04", "predicted_cost": 16, "product_id": "P2", "region": "EU"},
        {"label": "2026-01-05", "predicted_cost": 20, "product_id": "P2", "region": "EU"},
    ]

    pdf_bytes, report_name, metadata = report_module.build_forecast_report(
        rows,
        frequency="daily",
        model_version="1",
    )

    assert pdf_bytes.startswith(b"%PDF")
    assert report_name.startswith("forecast_daily_")
    assert metadata["row_count"] == 5
    assert metadata["forecast_total"] == 150
    assert metadata["forecast_average"] == 30
    assert metadata["forecast_max"] == 50
    assert metadata["trend_percent"] == 100
    assert metadata["highest_label"] == "2026-01-05"
