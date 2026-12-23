from __future__ import annotations

import io
from datetime import datetime, timezone
from typing import Iterable

import pandas as pd
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.pdfgen import canvas


def _money(value: float) -> str:
    return f"${value:,.2f}"


def _wrap(pdf: canvas.Canvas, text: str, x: float, y: float, width: float) -> float:
    line = ""
    for word in text.split():
        candidate = f"{line} {word}".strip()
        if pdf.stringWidth(candidate, "Helvetica", 9) <= width:
            line = candidate
        else:
            pdf.drawString(x, y, line)
            y -= 12
            line = word
    if line:
        pdf.drawString(x, y, line)
        y -= 12
    return y


def _forecast_frame(forecast_rows: Iterable[dict]) -> pd.DataFrame:
    frame = pd.DataFrame(forecast_rows)
    if frame.empty or not {"label", "predicted_cost"}.issubset(frame.columns):
        raise ValueError("Forecast data must contain label and predicted_cost columns.")

    frame["predicted_cost"] = pd.to_numeric(frame["predicted_cost"], errors="coerce")
    frame = frame.dropna(subset=["predicted_cost"]).sort_values("label")
    if frame.empty:
        raise ValueError("Forecast data contains no numeric predicted_cost values.")
    if frame["label"].isna().any():
        raise ValueError("Forecast data contains periods without a label.")
    return frame.groupby("label", as_index=False, sort=True)["predicted_cost"].sum()


def calculate_forecast_metrics(forecast_rows: Iterable[dict]) -> dict[str, object]:
    frame = _forecast_frame(forecast_rows)
    values = frame["predicted_cost"].astype(float)
    first_average = float(values.head(min(3, len(values))).mean())
    last_average = float(values.tail(min(3, len(values))).mean())
    top_rows = frame.nlargest(min(5, len(frame)), "predicted_cost")
    return {
        "row_count": len(frame),
        "forecast_total": float(values.sum()),
        "forecast_average": float(values.mean()),
        "forecast_min": float(values.min()),
        "forecast_max": float(values.max()),
        "trend_percent": (
            0.0 if first_average == 0 else (last_average - first_average) / first_average * 100
        ),
        "highest_label": str(top_rows.iloc[0]["label"]),
        "highest_periods": [
            {
                "label": str(row["label"]),
                "predicted_cost": float(row["predicted_cost"]),
            }
            for _, row in top_rows.iterrows()
        ],
    }


def build_forecast_report(
    forecast_rows: Iterable[dict],
    *,
    frequency: str,
    model_version: str,
    source_uri: str | None = None,
    narrative: dict[str, str | list[str]] | None = None,
    llm_status: str = "disabled",
    llm_model: str | None = None,
) -> tuple[bytes, str, dict[str, float | int | str]]:
    frame = _forecast_frame(forecast_rows)

    values = frame["predicted_cost"].astype(float)
    total = float(values.sum())
    average = float(values.mean())
    minimum = float(values.min())
    maximum = float(values.max())
    first_average = float(values.head(min(3, len(values))).mean())
    last_average = float(values.tail(min(3, len(values))).mean())
    trend_pct = 0.0 if first_average == 0 else (last_average - first_average) / first_average * 100

    top_rows = frame.nlargest(min(5, len(frame)), "predicted_cost")
    timestamp = datetime.now(timezone.utc)
    report_name = f"forecast_{frequency}_{timestamp.strftime('%Y%m%d_%H%M%S')}.pdf"

    if trend_pct > 1:
        trend_text = f"Costs are trending upward by approximately {trend_pct:.1f}% between the opening and latest periods."
    elif trend_pct < -1:
        trend_text = f"Costs are trending downward by approximately {abs(trend_pct):.1f}% between the opening and latest periods."
    else:
        trend_text = "Costs remain broadly stable between the opening and latest periods."

    summary = (
        f"The forecast covers {len(frame)} {frequency} periods and totals {_money(total)}. "
        f"The average period is {_money(average)}, with a minimum of {_money(minimum)} and "
        f"a maximum of {_money(maximum)}. {trend_text} The highest forecast period is "
        f"{top_rows.iloc[0]['label']} at {_money(maximum)}."
    )

    output = io.BytesIO()
    pdf = canvas.Canvas(output, pagesize=A4)
    width, height = A4

    pdf.setTitle(f"PredML {frequency.title()} Cost Forecast Report")
    pdf.setAuthor("PredML Cost Forecaster")
    pdf.setFillColor(colors.HexColor("#152b4a"))
    pdf.rect(0, height - 35 * mm, width, 35 * mm, fill=True, stroke=False)
    pdf.setFillColor(colors.white)
    pdf.setFont("Helvetica-Bold", 22)
    pdf.drawString(20 * mm, height - 20 * mm, "PredML Cost Forecast")
    pdf.setFont("Helvetica", 10)
    pdf.drawString(20 * mm, height - 27 * mm, f"{frequency.title()} forecast | Model {model_version}")

    y = height - 48 * mm
    pdf.setFillColor(colors.HexColor("#172033"))
    pdf.setFont("Helvetica-Bold", 15)
    pdf.drawString(20 * mm, y, "Executive Summary")
    y -= 24
    y = _wrap(pdf, summary, 20 * mm, y, width - 40 * mm)

    y -= 20
    pdf.setFont("Helvetica-Bold", 12)
    pdf.drawString(20 * mm, y, "Key Figures")
    y -= 28
    figures = [("Forecast total", _money(total)), ("Average period", _money(average)), ("Lowest period", _money(minimum)), ("Highest period", _money(maximum))]
    card_width = (width - 50 * mm) / 2
    card_height = 18 * mm
    for index, (label, value) in enumerate(figures):
        column = index % 2
        row = index // 2
        x = 20 * mm + column * (card_width + 10 * mm)
        card_y = y - row * (card_height + 5 * mm)
        pdf.setFillColor(colors.HexColor("#f3f6fb"))
        pdf.roundRect(x, card_y - card_height, card_width, card_height, 2 * mm, fill=True, stroke=False)
        pdf.setFillColor(colors.HexColor("#52627a"))
        pdf.setFont("Helvetica", 8)
        pdf.drawString(x + 4 * mm, card_y - 6 * mm, label)
        pdf.setFillColor(colors.HexColor("#172033"))
        pdf.setFont("Helvetica-Bold", 13)
        pdf.drawString(x + 4 * mm, card_y - 13 * mm, value)

    y -= 175
    pdf.setFillColor(colors.HexColor("#172033"))
    pdf.setFont("Helvetica-Bold", 12)
    pdf.drawString(20 * mm, y, "Forecast Trend")
    y -= 18

    chart_x = 20 * mm
    chart_y = y - 48 * mm
    chart_width = width - 40 * mm
    chart_height = 48 * mm
    pdf.setFillColor(colors.white)
    pdf.setStrokeColor(colors.HexColor("#d5deeb"))
    pdf.rect(chart_x, chart_y, chart_width, chart_height, fill=True, stroke=True)

    chart_values = values.tolist()
    if len(chart_values) == 1:
        chart_points = [(chart_x + chart_width / 2, chart_y + chart_height / 2)]
    else:
        chart_min = min(chart_values)
        chart_max = max(chart_values)
        spread = chart_max - chart_min
        chart_points = []
        for index, value in enumerate(chart_values):
            point_x = chart_x + index / (len(chart_values) - 1) * chart_width
            point_y = chart_y + ((value - chart_min) / spread * 0.8 + 0.1) * chart_height if spread else chart_y + chart_height / 2
            chart_points.append((point_x, point_y))

    pdf.setStrokeColor(colors.HexColor("#175cd3"))
    pdf.setLineWidth(2)
    for start, end in zip(chart_points, chart_points[1:]):
        pdf.line(start[0], start[1], end[0], end[1])

    y = chart_y - 34
    pdf.setFillColor(colors.HexColor("#172033"))
    pdf.setFont("Helvetica-Bold", 12)
    pdf.drawString(20 * mm, y, "Highest Forecast Periods")
    y -= 24
    pdf.setFont("Helvetica", 9)
    for _, row in top_rows.iterrows():
        pdf.drawString(22 * mm, y, str(row["label"]))
        pdf.drawRightString(width - 22 * mm, y, _money(float(row["predicted_cost"])))
        y -= 18

    y -= 20
    pdf.setFont("Helvetica", 8)
    pdf.setFillColor(colors.HexColor("#52627a"))
    pdf.drawString(20 * mm, y, f"Generated: {timestamp.strftime('%Y-%m-%d %H:%M UTC')}")
    llm_message = {
        "success": "LLM narrative: Bedrock response validated.",
        "fallback": "LLM narrative: deterministic fallback used.",
        "disabled": "LLM narrative: Bedrock call disabled.",
    }.get(llm_status, "LLM narrative: status unavailable.")
    y -= 13
    pdf.drawString(20 * mm, y, llm_message)
    if source_uri:
        y -= 16
        _wrap(pdf, f"Source forecast: {source_uri}", 20 * mm, y, width - 40 * mm)

    if narrative:
        pdf.showPage()
        pdf.setFillColor(colors.HexColor("#152b4a"))
        pdf.rect(0, height - 30 * mm, width, 30 * mm, fill=True, stroke=False)
        pdf.setFillColor(colors.white)
        pdf.setFont("Helvetica-Bold", 18)
        pdf.drawString(20 * mm, height - 18 * mm, "AI-Generated Business Insights")
        pdf.setFont("Helvetica", 9)
        pdf.drawString(
            20 * mm,
            height - 24 * mm,
            f"Bedrock model {llm_model or 'configured model'} | Validated response",
        )

        y = height - 42 * mm
        sections = [
            ("Executive Summary", [str(narrative["executive_summary"])]),
            ("Trend Assessment", [str(narrative["trend_assessment"])]),
            ("Management Attention", narrative["management_attention"]),
            ("Recommended Actions", narrative["recommended_actions"]),
            ("Assumptions and Caveats", narrative["assumptions_and_caveats"]),
        ]
        for heading, items in sections:
            if y < 45:
                pdf.showPage()
                y = height - 25 * mm
            pdf.setFillColor(colors.HexColor("#172033"))
            pdf.setFont("Helvetica-Bold", 12)
            pdf.drawString(20 * mm, y, heading)
            y -= 18
            pdf.setFillColor(colors.HexColor("#172033"))
            pdf.setFont("Helvetica", 9)
            for item in items:
                y = _wrap(pdf, f"- {item}", 22 * mm, y, width - 44 * mm)
                if y < 45:
                    pdf.showPage()
                    y = height - 25 * mm
            y -= 8

    pdf.save()
    pdf_bytes = output.getvalue()
    metadata: dict[str, float | int | str] = {
        "row_count": len(frame),
        "forecast_total": total,
        "forecast_average": average,
        "forecast_min": minimum,
        "forecast_max": maximum,
        "trend_percent": trend_pct,
        "highest_label": str(top_rows.iloc[0]["label"]),
        "generated_at": timestamp.isoformat(),
        "llm_status": llm_status,
    }
    return pdf_bytes, report_name, metadata
