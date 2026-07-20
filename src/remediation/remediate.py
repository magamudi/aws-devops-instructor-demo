"""Restore a Lambda alias to the approved version recorded in Parameter Store."""
from __future__ import annotations

import json
import logging
import os
import re
from typing import Any

import boto3

LOGGER = logging.getLogger()
LOGGER.setLevel(logging.INFO)
LAMBDA = boto3.client("lambda")
SSM = boto3.client("ssm")
PUBLISHED_VERSION = re.compile(r"^[1-9][0-9]*$")


def handler(event: dict[str, Any], context: Any) -> dict[str, Any]:
    """Handle a CloudWatch ALARM event and restore the approved Lambda version."""
    del context

    function_name = os.environ["TARGET_FUNCTION_NAME"]
    alias_name = os.environ.get("TARGET_ALIAS", "live")
    parameter_name = os.environ["KNOWN_GOOD_PARAMETER"]

    state = event.get("detail", {}).get("state", {}).get("value")
    alarm_name = event.get("detail", {}).get("alarmName", "unknown")
    if state != "ALARM":
        LOGGER.info("Ignoring event in state %s", state)
        return {"status": "ignored", "state": state}

    known_good = (
        SSM.get_parameter(Name=parameter_name)["Parameter"]["Value"].strip()
    )
    if not PUBLISHED_VERSION.fullmatch(known_good):
        raise ValueError(
            f"SSM parameter {parameter_name!r} does not contain a valid "
            f"published Lambda version: {known_good!r}"
        )

    before = LAMBDA.get_alias(FunctionName=function_name, Name=alias_name)
    previous_version = before["FunctionVersion"]
    weights = before.get("RoutingConfig", {}).get("AdditionalVersionWeights", {})

    if previous_version == known_good and not weights:
        result = {
            "status": "already-known-good",
            "alarm": alarm_name,
            "previous_version": previous_version,
            "restored_version": known_good,
        }
        LOGGER.info(json.dumps(result))
        return result

    after = LAMBDA.update_alias(
        FunctionName=function_name,
        Name=alias_name,
        FunctionVersion=known_good,
        Description=f"Automatically restored after alarm {alarm_name}",
        RoutingConfig={"AdditionalVersionWeights": {}},
    )

    result = {
        "status": "remediated",
        "alarm": alarm_name,
        "previous_version": previous_version,
        "restored_version": after["FunctionVersion"],
    }
    LOGGER.info(json.dumps(result))
    return result
