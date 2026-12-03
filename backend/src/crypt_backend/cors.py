from functools import wraps

from django.conf import settings
from django.http import HttpResponse, HttpResponseForbidden
from django.utils.cache import patch_vary_headers
from django.views.decorators.http import require_http_methods


def local_cors(method, *, authorized=False, credentials=False):
    methods = (method,) if isinstance(method, str) else tuple(method)

    def decorate(view):
        view = require_http_methods(methods)(view)

        @wraps(view)
        def wrapped(request, *args, **kwargs):
            origin = request.headers.get("Origin")
            origin_allowed = origin in settings.WEB_ORIGINS
            if request.method == "OPTIONS" and origin is not None:
                response = _preflight(
                    request, methods, origin_allowed, authorized, credentials
                )
                patch_vary_headers(
                    response,
                    ["Access-Control-Request-Method", "Access-Control-Request-Headers"],
                )
            elif credentials and origin is not None and not origin_allowed:
                response = HttpResponseForbidden()
            else:
                response = view(request, *args, **kwargs)
            if origin_allowed:
                response["Access-Control-Allow-Origin"] = origin
                if credentials:
                    response["Access-Control-Allow-Credentials"] = "true"
            if credentials:
                response["Cache-Control"] = "no-store"
            patch_vary_headers(response, ["Origin"])
            return response

        return wrapped

    return decorate


def _preflight(request, methods, origin_allowed, authorized, credentials):
    requested_method = request.headers.get("Access-Control-Request-Method")
    requested_headers = request.headers.get("Access-Control-Request-Headers", "")
    headers = {
        header.strip().lower()
        for header in requested_headers.split(",")
        if header.strip()
    }
    allowed_headers = {}
    if requested_method == "POST":
        allowed_headers["content-type"] = "Content-Type"
    if authorized:
        allowed_headers["authorization"] = "Authorization"
    if credentials:
        allowed_headers["x-crypt-session"] = "X-Crypt-Session"
    if (
        not origin_allowed
        or requested_method not in methods
        or not headers <= allowed_headers.keys()
    ):
        return HttpResponseForbidden()

    response = HttpResponse(status=204)
    response["Access-Control-Allow-Methods"] = requested_method
    if headers:
        response["Access-Control-Allow-Headers"] = ", ".join(
            allowed_headers[name] for name in sorted(headers)
        )
    return response
