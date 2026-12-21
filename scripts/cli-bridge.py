# /// script
# requires-python = ">=3.12"
# dependencies = ["mcp>=1.26,<2"]
# ///
"""Expose selected CLI operations to QuietGPT through Streamable HTTP MCP."""

import argparse
from datetime import date, datetime
import hmac
import json
import os
import re
import shutil
import subprocess
from typing import Annotated, Literal

from mcp.server.fastmcp import FastMCP
from mcp.server.transport_security import TransportSecuritySettings
from pydantic import Field
import uvicorn


def build_server(trenes: str, hostnames: list[str], port: int) -> FastMCP:
    server = FastMCP(
        "QuietGPT CLI Bridge",
        host="127.0.0.1",
        port=port,
        json_response=True,
        stateless_http=True,
        max_request_body_size=32_768,
        transport_security=TransportSecuritySettings(
            enable_dns_rebinding_protection=True,
            allowed_hosts=["127.0.0.1", f"127.0.0.1:{port}", "localhost", f"localhost:{port}", *hostnames],
            allowed_origins=[],
        ),
    )

    @server.tool(annotations={"readOnlyHint": True, "openWorldHint": True})
    def search_trains(
        origin: Annotated[str, Field(description="Departure city or railway station, e.g. Madrid")],
        destination: Annotated[str, Field(description="Arrival city or railway station, e.g. Barcelona")],
        travel_date: Annotated[str, Field(description="Travel date as YYYY-MM-DD in Spain")],
        after: Annotated[str, Field(description="Earliest departure in 24-hour HH:MM")] = "00:00",
        before: Annotated[str, Field(description="Latest departure in 24-hour HH:MM")] = "23:59",
        adults: Annotated[int, Field(ge=1, le=9, description="Number of adult passengers")] = 1,
        order: Annotated[Literal["price", "time"], Field(description="Sort by price or time")] = "time",
        operator: Annotated[Literal["renfe", "iryo"], Field(description="Rail operator")] = "renfe",
    ) -> str:
        """Find published train departures and fares in Spain. Busca trenes; consulta horarios y precios."""
        origin = station(origin)
        destination = station(destination)
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", travel_date):
            raise ValueError("Use YYYY-MM-DD for the travel date.")
        day = date.fromisoformat(travel_date).isoformat()
        start, end = clock(after), clock(before)
        if start > end:
            raise ValueError("The departure window must end after it starts.")
        args = [
            "buscar", "--fecha", day, "--desde", start, "--hasta", end, "--adultos", str(adults),
            "--operadores", operator, "--orden", "precio" if order == "price" else "hora",
            "--directo", "--json", "--", origin, destination,
        ]
        result = run_cli(trenes, args)
        if not isinstance(result, dict):
            raise RuntimeError("The search did not return a route.")
        journeys = []
        for leg in result.get("out", []):
            trains = leg.get("trains") or []
            options = [summarize_train(train) for train in trains]
            if order == "price":
                options.sort(key=lambda train: (train.get("total_eur", float("inf")), train.get("departure", "")))
            else:
                options.sort(key=lambda train: train.get("departure", ""))
            journeys.append({
                "status": leg.get("status"), "message": leg.get("message"),
                "fetched_at": leg.get("fetched_at"), "cached": leg.get("cached"),
                "total_trains": len(trains), "trains": options[:4],
            })
        payload = {"date": day, "operator": operator, "adults": adults, "journeys": journeys}
        return json.dumps(payload, ensure_ascii=False, separators=(",", ":"))

    @server.tool(annotations={"readOnlyHint": True, "openWorldHint": False})
    def lookup_train_stations(
        query: Annotated[str, Field(description="City or station name, e.g. Barcelona")],
    ) -> str:
        """Resolve the city or station name against the installed trenes CLI."""
        result = run_cli(trenes, ["estaciones", "--json", "--", station(query)])
        if isinstance(result, list):
            result = [{"code": row.get("code"), "name": row.get("name")} for row in result[:12]]
        return json.dumps(result, ensure_ascii=False, separators=(",", ":"))

    return server


def summarize_train(train: dict) -> dict:
    summary = {key: train[key] for key in ("kind", "service", "departure", "arrival", "origin", "destination", "available") if key in train}
    fares = [fare for fare in train.get("fares") or [] if isinstance(fare.get("total_cents"), int)]
    if fares:
        cheapest = min(fares, key=lambda fare: fare["total_cents"])
        summary["lowest_fare"] = cheapest.get("name")
        summary["total_eur"] = cheapest["total_cents"] / 100
    return summary


def run_cli(executable: str, args: list[str]) -> dict | list:
    try:
        environment = dict(os.environ)
        environment.pop("QUIETGPT_CLI_TOKEN", None)
        result = subprocess.run(
            [executable, *args], check=False, stdin=subprocess.DEVNULL,
            capture_output=True, text=True, timeout=30, env=environment,
        )
    except subprocess.TimeoutExpired as error:
        raise RuntimeError("The CLI timed out before it returned data.") from error
    try:
        payload = json.loads(result.stdout)
    except json.JSONDecodeError as error:
        message = (result.stderr or result.stdout).strip().splitlines()
        detail = message[-1][:240] if message else f"CLI exit code {result.returncode}."
        raise RuntimeError(detail) from error
    if not isinstance(payload, (dict, list)):
        raise RuntimeError("The CLI returned an unexpected response.")
    return payload


def station(value: str) -> str:
    value = value.strip()
    if not value or len(value) > 80 or value.startswith("-") or any(ord(char) < 32 for char in value):
        raise ValueError("Enter a city or railway station.")
    return value


def clock(value: str) -> str:
    if not re.fullmatch(r"\d{2}:\d{2}", value):
        raise ValueError("Enter a time in HH:MM format.")
    return datetime.strptime(value, "%H:%M").strftime("%H:%M")


class BearerRequired:
    def __init__(self, app, token: str):
        self.app = app
        self.authorization = f"Bearer {token}".encode()

    async def __call__(self, scope, receive, send):
        if scope["type"] == "http":
            supplied = dict(scope["headers"]).get(b"authorization", b"")
            if not hmac.compare_digest(supplied, self.authorization):
                await send({"type": "http.response.start", "status": 401, "headers": [(b"www-authenticate", b"Bearer")]})
                await send({"type": "http.response.body", "body": b"Authorization required"})
                return
        await self.app(scope, receive, send)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--trenes", default="trenes", help="Path to the installed trenes executable")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--public-host", action="append", default=[], help="Additional Host allowed through your private HTTPS reverse proxy")
    args = parser.parse_args()
    trenes = shutil.which(args.trenes)
    if trenes is None:
        parser.error("Install trenes or provide its path with --trenes.")
    token = os.environ.get("QUIETGPT_CLI_TOKEN", "")
    if len(token) < 24 or not token.isascii() or any(not 33 <= ord(char) <= 126 for char in token):
        parser.error("Set QUIETGPT_CLI_TOKEN to a random token of at least 24 printable ASCII characters.")
    app = build_server(trenes, args.public_host, args.port).streamable_http_app()
    uvicorn.run(BearerRequired(app, token), host="127.0.0.1", port=args.port, access_log=False)


if __name__ == "__main__":
    main()
