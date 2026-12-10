import os
import json
import hashlib
import boto3

from datetime import datetime, timezone
from boto3.dynamodb.types import TypeDeserializer
from boto3.dynamodb.conditions import Key, Attr
from botocore.exceptions import ClientError

stepfunctions = boto3.client("stepfunctions")
dynamodb = boto3.resource("dynamodb")

deserializer = TypeDeserializer()

STATE_MACHINE_ARN = os.environ["STATE_MACHINE_ARN"]

inventory = dynamodb.Table(
    os.environ["INVENTORY_TABLE"]
)

replenishment = dynamodb.Table(
    os.environ["REPLENISHMENT_TABLE"]
)

suppliers = dynamodb.Table(
    os.environ["SUPPLIERS_TABLE"]
)


def deserialize(image):
    return {
        key: deserializer.deserialize(value)
        for key, value in image.items()
    }


def has_pending_order(business_id, product_id):
    params = {
        "KeyConditionExpression":
            Key("business_id").eq(business_id),

        "FilterExpression":
            Attr("product_id").eq(product_id)
            & Attr("status").is_in([
    "PENDING",
    "SENDING",
    "SENT",
    "DELIVERY_FAILED"
]),

        "ConsistentRead": True
    }

    while True:
        result = replenishment.query(**params)

        if result.get("Items"):
            return True

        if "LastEvaluatedKey" not in result:
            return False

        params["ExclusiveStartKey"] = (
            result["LastEvaluatedKey"]
        )


def start_replenishment(product, event_id):

    business_id = product["business_id"]
    product_id = product["product_id"]

    # Consultar el estado actual del producto.
    current = inventory.get_item(
        Key={
            "business_id": business_id,
            "product_id": product_id
        },
        ConsistentRead=True
    ).get("Item")

    if not current:
        return False

    stock = int(current.get("stock", 0))
    minimum = int(current.get("min_stock", 0))

    if minimum <= 0 or stock >= minimum:
        return False

    if has_pending_order(business_id, product_id):
        print("El producto ya tiene una orden abierta")
        return False

    supplier_id = current.get("supplier_id", "")
    supplier = {}

    if supplier_id:
        supplier = suppliers.get_item(
            Key={
                "business_id": business_id,
                "supplier_id": supplier_id
            },
            ConsistentRead=True
        ).get("Item", {})

    order_id = hashlib.sha256(
        f"{business_id}:{product_id}:{event_id}"
        .encode("utf-8")
    ).hexdigest()

    order = {
        "order_id": order_id,
        "business_id": business_id,
        "product_id": product_id,
        "product_name": current["name"],
        "current_stock": stock,
        "min_stock": minimum,
        "requested_quantity": max(
            minimum * 2 - stock, 1
        ),
        "supplier_id": supplier_id,
        "supplier_name": supplier.get("name", ""),
        "supplier_email": supplier.get("email", ""),
        "created_at": datetime.now(
            timezone.utc
        ).isoformat()
    }

    try:
        stepfunctions.start_execution(
            stateMachineArn=STATE_MACHINE_ARN,
            name=order_id,
            input=json.dumps(order, sort_keys=True)
        )

        print("Reposicion iniciada:", order_id)

        return True

    except ClientError as error:

        if error.response["Error"]["Code"] == (
            "ExecutionAlreadyExists"
        ):
            return False

        raise


def scheduled_check(event):

    checked = 0
    generated = 0
    params = {}

    while True:

        result = inventory.scan(**params)

        for product in result.get("Items", []):

            checked += 1

            stock = int(product.get("stock", 0))
            minimum = int(product.get("min_stock", 0))

            if minimum <= 0 or stock >= minimum:
                continue

            # Identificador de la revision programada.
            event_id = event.get("id") or datetime.now(
                timezone.utc
            ).strftime("%Y-%m-%d-%H-%M")

            if start_replenishment(product, event_id):
                generated += 1

        if "LastEvaluatedKey" not in result:
            break

        params["ExclusiveStartKey"] = (
            result["LastEvaluatedKey"]
        )

    summary = {
        "mode": "scheduled",
        "checked": checked,
        "generated": generated
    }

    print(json.dumps(summary))

    return summary


def process_stream(event):

    processed = 0

    for record in event.get("Records", []):

        if record.get("eventName") not in [
            "INSERT", "MODIFY"
        ]:
            continue

        images = record["dynamodb"]

        new = deserialize(
            images.get("NewImage", {})
        )

        old = deserialize(
            images.get("OldImage", {})
        )

        stock = int(new.get("stock", 0))
        minimum = int(new.get("min_stock", 0))

        if minimum <= 0 or stock >= minimum:
            continue

        if old:
            old_stock = int(old.get("stock", 0))
            old_minimum = int(old.get("min_stock", 0))

            if old_stock < old_minimum:
                continue

        if start_replenishment(
            new,
            record["eventID"]
        ):
            processed += 1

    summary = {
        "mode": "stream",
        "processed": processed
    }

    print(json.dumps(summary))

    return summary


def handler(event, context):

    if "Records" in event:
        return process_stream(event)

    if (
        event.get("source") == "aws.events"
        or event.get("action") == "check_inventory"
    ):
        return scheduled_check(event)

    return {
        "error": "Evento no reconocido"
    }
