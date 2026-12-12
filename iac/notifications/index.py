import os
import boto3
import textwrap

from email.message import EmailMessage
from datetime import datetime, timezone
from botocore.exceptions import ClientError

ses = boto3.client("ses")
dynamodb = boto3.resource("dynamodb")

SENDER = os.environ["SENDER_EMAIL"]

orders = dynamodb.Table(
    os.environ["REPLENISHMENT_TABLE"]
)

def pdf_escape(value):
    return (
        str(value)
        .replace("\\", "\\\\")
        .replace("(", "\\(")
        .replace(")", "\\)")
        .replace("\r", " ")
        .replace("\n", " ")
    )


def generate_order_pdf(order):

    lines = [
        "SAFESTOCK",
        "SOLICITUD DE REPOSICION AUTOMATICA",
        "",
        "Documento de prueba universitaria.",
        "No representa una orden comercial vinculante.",
        "",
        f"Orden: {order['order_id']}",
        f"Negocio: {order['business_id']}",
        f"Fecha: {order.get('created_at', '')}",
        "",
        "DATOS DEL PROVEEDOR",
        f"Proveedor: {order.get('supplier_name', '')}",
        f"Correo: {order.get('supplier_email', '')}",
        "",
        "DETALLE DEL PRODUCTO",
        f"Producto: {order.get('product_name', '')}",
        f"Stock actual: {order.get('current_stock', 0)}",
        f"Stock minimo: {order.get('min_stock', 0)}",
        "",
        "CANTIDAD SOLICITADA",
        f"{order.get('requested_quantity', 0)} unidades",
        "",
        "Generado automaticamente por SafeStock."
    ]

    commands = [
        "0.06 0.17 0.25 rg",
        "BT",
        "/F1 24 Tf",
        "50 790 Td",
        "(SAFESTOCK) Tj",
        "ET",
        "0.08 0.50 0.36 RG",
        "2 w",
        "50 770 m 545 770 l S",
        "0.10 0.17 0.22 rg",
        "BT",
        "/F1 11 Tf",
        "50 745 Td",
        "17 TL"
    ]

    for line in lines[1:]:

        wrapped = textwrap.wrap(
            line,
            width=82
        ) or [""]

        for part in wrapped:
            commands.append(
                f"({pdf_escape(part)}) Tj"
            )

            commands.append("T*")

    commands.append("ET")

    stream = "\n".join(commands).encode(
        "cp1252",
        errors="replace"
    )

    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",

        b"<< /Type /Pages /Kids [3 0 R] "
        b"/Count 1 >>",

        b"<< /Type /Page /Parent 2 0 R "
        b"/MediaBox [0 0 595 842] "
        b"/Resources << /Font << /F1 4 0 R >> >> "
        b"/Contents 5 0 R >>",

        b"<< /Type /Font /Subtype /Type1 "
        b"/BaseFont /Helvetica "
        b"/Encoding /WinAnsiEncoding >>",

        (
            f"<< /Length {len(stream)} >>\n"
            "stream\n"
        ).encode("ascii")
        + stream
        + b"\nendstream"
    ]

    pdf = bytearray(b"%PDF-1.4\n")

    offsets = [0]

    for number, obj in enumerate(objects, start=1):

        offsets.append(len(pdf))

        pdf.extend(
            f"{number} 0 obj\n".encode("ascii")
        )

        pdf.extend(obj)
        pdf.extend(b"\nendobj\n")

    xref_position = len(pdf)

    pdf.extend(
        f"xref\n0 {len(offsets)}\n".encode("ascii")
    )

    pdf.extend(b"0000000000 65535 f \n")

    for offset in offsets[1:]:

        pdf.extend(
            f"{offset:010d} 00000 n \n".encode("ascii")
        )

    pdf.extend(
        (
            f"trailer\n"
            f"<< /Size {len(offsets)} /Root 1 0 R >>\n"
            f"startxref\n{xref_position}\n"
            f"%%EOF\n"
        ).encode("ascii")
    )

    return bytes(pdf)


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

        pdf_content = generate_order_pdf(order)

        email = EmailMessage()

        email["From"] = SENDER
        email["To"] = recipient
        email["Subject"] = subject

        email.set_content(body)

        email.add_attachment(
            pdf_content,
            maintype="application",
            subtype="pdf",
            filename=f"SafeStock-{order_id[:12]}.pdf"
        )

        result = ses.send_raw_email(
            Source=SENDER,

            Destinations=[recipient],

            RawMessage={
                "Data": email.as_bytes()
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
