import os
import boto3

from datetime import datetime, timezone
from botocore.exceptions import ClientError

ses = boto3.client("ses")
dynamodb = boto3.resource("dynamodb")

SENDER = os.environ["SENDER_EMAIL"]

orders = dynamodb.Table(
    os.environ["REPLENISHMENT_TABLE"]
)


def handler(event, context):

    business_id = event["business_id"]
    order_id = event["order_id"]

    key = {
        "business_id": business_id,
        "order_id": order_id
    }

    order = orders.get_item(
        Key=key,
        ConsistentRead=True
    ).get("Item")

    if not order:
        raise ValueError("Orden no encontrada")

    if order.get("status") == "SENT":
        return {
            "status": "ALREADY_SENT",
            "order_id": order_id
        }

    if not order.get("supplier_id"):
        return {
            "status": "NO_SUPPLIER",
            "order_id": order_id
        }

    # Reservar la orden antes de enviar.
    try:
        orders.update_item(
            Key=key,
            UpdateExpression="SET #s = :sending",
            ConditionExpression="#s = :pending",
            ExpressionAttributeNames={
                "#s": "status"
            },
            ExpressionAttributeValues={
                ":pending": "PENDING",
                ":sending": "SENDING"
            }
        )

    except ClientError as error:
        if error.response["Error"]["Code"] == (
            "ConditionalCheckFailedException"
        ):
            return {
                "status": "SKIPPED",
                "order_id": order_id
            }

        raise

    # Modo universitario: enviar exclusivamente
    # al correo personal verificado.
    recipient = SENDER

    subject = (
        "[SafeStock - PRUEBA] Orden de reposicion"
    )

    body = f"""
SAFESTOCK
SOLICITUD DE REPOSICION AUTOMATICA

Este mensaje corresponde a una prueba universitaria.
No representa una orden comercial vinculante.

Orden: {order_id}
Negocio: {business_id}

Proveedor: {order.get("supplier_name", "")}
Producto: {order.get("product_name", "")}

Stock actual: {order.get("current_stock", 0)}
Stock minimo: {order.get("min_stock", 0)}

Cantidad solicitada:
{order.get("requested_quantity", 0)} unidades.

Fecha: {order.get("created_at", "")}

Mensaje generado automaticamente por SafeStock.
"""

    try:
        result = ses.send_email(
            Source=SENDER,
            Destination={
                "ToAddresses": [recipient]
            },
            Message={
                "Subject": {
                    "Data": subject,
                    "Charset": "UTF-8"
                },
                "Body": {
                    "Text": {
                        "Data": body,
                        "Charset": "UTF-8"
                    }
                }
            }
        )

    except Exception:
        # No reintentar ciegamente un envio
        # cuyo resultado podria ser incierto.
        orders.update_item(
            Key=key,
            UpdateExpression="SET #s = :failed",
            ExpressionAttributeNames={
                "#s": "status"
            },
            ExpressionAttributeValues={
                ":failed": "DELIVERY_FAILED"
            }
        )

        raise

    message_id = result["MessageId"]

    orders.update_item(
        Key=key,
        UpdateExpression=(
            "SET #s = :sent, "
            "sent_at = :date, "
            "message_id = :message"
        ),
        ExpressionAttributeNames={
            "#s": "status"
        },
        ExpressionAttributeValues={
            ":sent": "SENT",
            ":date": datetime.now(
                timezone.utc
            ).isoformat(),
            ":message": message_id
        }
    )

    return {
        "status": "SENT",
        "order_id": order_id,
        "message_id": message_id
    }
