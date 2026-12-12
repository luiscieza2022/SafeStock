import os
import json
import time
import math
import getpass
import urllib.request
import urllib.error

from collections import Counter
from concurrent.futures import ThreadPoolExecutor


REGION = "us-east-2"

API_URL = os.environ.get(
    "SAFESTOCK_API_URL",
    ""
).strip().rstrip("/")

CLIENT_ID = os.environ.get(
    "SAFESTOCK_CLIENT_ID",
    ""
).strip()

TOTAL_REQUESTS = 50

CONCURRENT_USERS = 3


if not API_URL:

    API_URL = input(
        "API Gateway URL: "
    ).strip().rstrip("/")


if not CLIENT_ID:

    CLIENT_ID = input(
        "Cognito Client ID: "
    ).strip()


EMAIL = input(
    "Correo del usuario SafeStock: "
).strip()

PASSWORD = getpass.getpass(
    "Contraseña: "
)


def authenticate():

    url = (
        f"https://cognito-idp."
        f"{REGION}.amazonaws.com/"
    )

    payload = {

        "AuthFlow": "USER_PASSWORD_AUTH",

        "ClientId": CLIENT_ID,

        "AuthParameters": {
            "USERNAME": EMAIL,
            "PASSWORD": PASSWORD
        }
    }

    request = urllib.request.Request(

        url,

        data=json.dumps(
            payload
        ).encode("utf-8"),

        headers={

            "Content-Type":
                "application/x-amz-json-1.1",

            "X-Amz-Target":
                "AWSCognitoIdentityProviderService.InitiateAuth"
        },

        method="POST"
    )

    with urllib.request.urlopen(
        request,
        timeout=15
    ) as response:

        result = json.loads(
            response.read()
        )

    token = result.get(
        "AuthenticationResult",
        {}
    ).get("IdToken")

    if not token:

        raise RuntimeError(
            "No se obtuvo el token de autenticacion"
        )

    return token


try:

    TOKEN = authenticate()

except urllib.error.HTTPError as error:

    print(
        "Error de autenticacion:",
        error.code
    )

    raise SystemExit(1)

except Exception as error:

    print(
        "No se pudo autenticar:",
        type(error).__name__
    )

    raise SystemExit(1)

finally:

    del PASSWORD


def execute_request(_):

    request = urllib.request.Request(

        API_URL + "/inventory",

        data=json.dumps({
            "action": "list_products"
        }).encode("utf-8"),

        headers={

            "Authorization":
                f"Bearer {TOKEN}",

            "Content-Type":
                "application/json"
        },

        method="POST"
    )

    start = time.perf_counter()

    try:

        with urllib.request.urlopen(
            request,
            timeout=15
        ) as response:

            response.read()

            status = response.status

    except urllib.error.HTTPError as error:

        status = error.code

    except Exception:

        status = 0

    elapsed = (
        time.perf_counter() - start
    ) * 1000

    time.sleep(0.4)

    return elapsed, status


print("\nAutenticacion correcta.")

print("Iniciando pruebas de SafeStock...\n")

test_start = time.perf_counter()


with ThreadPoolExecutor(
    max_workers=CONCURRENT_USERS
) as executor:

    results = list(
        executor.map(
            execute_request,
            range(TOTAL_REQUESTS)
        )
    )


test_duration = (
    time.perf_counter() - test_start
)


successful = sorted(
    elapsed
    for elapsed, status in results
    if status == 200
)

errors = TOTAL_REQUESTS - len(successful)

status_counts = Counter(
    status for _, status in results
)


print("\n===================================")
print("      RESULTADOS DE SAFESTOCK")
print("===================================")

print(
    "Solicitudes totales:",
    TOTAL_REQUESTS
)

print(
    "Concurrencia:",
    CONCURRENT_USERS
)

print(
    "Solicitudes correctas:",
    len(successful)
)

print(
    "Solicitudes fallidas:",
    errors
)

print(
    f"Duracion total: {test_duration:.2f} s"
)

print(
    f"Solicitudes por segundo: "
    f"{TOTAL_REQUESTS / test_duration:.2f}"
)

print(
    f"Tasa de exito: "
    f"{len(successful) / TOTAL_REQUESTS * 100:.2f}%"
)


if successful:

    average = (
        sum(successful) /
        len(successful)
    )

    p95_index = (
        math.ceil(
            len(successful) * 0.95
        ) - 1
    )

    p95 = successful[p95_index]

    print(
        f"Latencia promedio: {average:.2f} ms"
    )

    print(
        f"Latencia minima: {min(successful):.2f} ms"
    )

    print(
        f"Latencia maxima: {max(successful):.2f} ms"
    )

    print(
        f"Percentil 95: {p95:.2f} ms"
    )

    print("\nEvaluacion del rendimiento:")

    if p95 < 800 and errors == 0:

        print("PRUEBA INICIAL APROBADA")

    else:

        print("REQUIERE REVISION")

else:

    print(
        "No existen solicitudes exitosas."
    )


print("\nCODIGOS HTTP:")

for status, count in sorted(
    status_counts.items()
):

    print(
        f"HTTP {status}: {count}"
    )


print("===================================")

del TOKEN
