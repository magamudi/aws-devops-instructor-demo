"""Lambda application used for the AWS DevOps instructor demonstration."""
from __future__ import annotations

import json
from typing import Any

from build_info import APP_BUILD_LABEL


def handler(event: dict[str, Any], context: Any) -> dict[str, Any]:
    """Return build information or deliberately fail for the rollback demo."""
    payload = event if isinstance(event, dict) else {}

    if payload.get("force_error") is True or payload.get("action") == "fail":
        error_context = {
            "message": "Intentional application error for CodeDeploy rollback demo",
            "app_version": APP_BUILD_LABEL,
            "lambda_version": getattr(context, "function_version", "unknown"),
        }
        print(json.dumps(error_context))
        raise RuntimeError(error_context["message"])

    body = {
        "message": "AWS DevOps instructor demo",
        "app_version": APP_BUILD_LABEL,
        "lambda_version": getattr(context, "function_version", "unknown"),
        "invoked_arn": getattr(context, "invoked_function_arn", "unknown"),
    }
    print(json.dumps(body))
    return {"statusCode": 200, "body": json.dumps(body)}
