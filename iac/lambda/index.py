import json
import os
import uuid
import boto3

from decimal import Decimal
from datetime import datetime, timezone
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
table = dynamodb.Table(os.environ["INVENTORY_TABLE"])

suppliers_table = dynamodb.Table(
    os.environ["SUPPLIERS_TABLE"]
)

replenishment_table = dynamodb.Table(
    os.environ["REPLENISHMENT_TABLE"]
)

def response(status, data):
    return {
        "statusCode": status,
        "headers": {
            "Content-Type": "application/json"
        },
        "body": json.dumps(
            data,
            default=lambda value: str(value)
        )
    }


def create_product(data):
    required = [
        "business_id",
        "name",
        "price",
        "stock",
        "min_stock"
    ]

    for field in required:
        if field not in data:
            return response(400, {
                "error": f"Campo obligatorio: {field}"
            })

    price = Decimal(str(data["price"]))
    stock = Decimal(str(data["stock"]))
    min_stock = Decimal(str(data["min_stock"]))

    if not all(x.is_finite() for x in
               [price, stock, min_stock]):
        return response(400, {
            "error": "Valores numericos invalidos"
        })

    if price < 0 or stock < 0 or min_stock < 0:
        return response(400, {
            "error": "No se permiten valores negativos"
        })

    if stock != int(stock) or min_stock != int(min_stock):
        return response(400, {
            "error": "El stock debe ser un numero entero"
        })

    product = {
        "business_id": data["business_id"],
        "product_id": str(uuid.uuid4()),
        "name": data["name"],
        "category": data.get("category", "General"),
        "price": price,
        "stock": int(stock),
        "min_stock": int(min_stock),
        "created_at": datetime.now(
            timezone.utc
        ).isoformat()
    }

    table.put_item(
        Item=product,
        ConditionExpression=(
            "attribute_not_exists(product_id)"
        )
    )

    return response(201, {
        "message": "Producto registrado correctamente",
        "product": product
    })


def list_products(data):
    business_id = data.get("business_id")

    if not business_id:
        return response(400, {
            "error": "business_id es obligatorio"
        })

    from boto3.dynamodb.conditions import Key

    params = {
        "KeyConditionExpression":
            Key("business_id").eq(business_id)
    }

    products = []

    while True:
        result = table.query(**params)
        products.extend(result.get("Items", []))

        if "LastEvaluatedKey" not in result:
            break

        params["ExclusiveStartKey"] = (
            result["LastEvaluatedKey"]
        )

    return response(200, {
        "business_id": business_id,
        "total": len(products),
        "products": products
    })


def get_product(data):
    business_id = data.get("business_id")
    product_id = data.get("product_id")

    if not business_id or not product_id:
        return response(400, {
            "error": "Identificadores obligatorios"
        })

    result = table.get_item(
        Key={
            "business_id": business_id,
            "product_id": product_id
        }
    )

    product = result.get("Item")

    if not product:
        return response(404, {
            "error": "Producto no encontrado"
        })

    return response(200, product)

def product_key(data):
    business_id = data.get("business_id")
    product_id = data.get("product_id")

    if not isinstance(business_id, str) or not business_id.strip():
        raise ValueError("business_id obligatorio")

    if not isinstance(product_id, str) or not product_id.strip():
        raise ValueError("product_id obligatorio")

    return {
        "business_id": business_id,
        "product_id": product_id
    }


def update_product(data):
    key = product_key(data)
    values = {}
    names = {}
    updates = []

    allowed = ["name", "category", "price", "min_stock"]

    for field in allowed:
        if field not in data:
            continue

        value = data[field]

        if field in ["price", "min_stock"]:
            value = Decimal(str(value))

            if not value.is_finite() or value < 0:
                return response(400, {
                    "error": "Valor numerico invalido"
                })

            if field == "min_stock" and value != int(value):
                return response(400, {
                    "error": "Stock minimo debe ser entero"
                })
        else:
            if not isinstance(value, str) or not value.strip():
                return response(400, {
                    "error": "Texto invalido"
                })

        names[f"#{field}"] = field
        values[f":{field}"] = value
        updates.append(f"#{field} = :{field}")

    if not updates:
        return response(400, {
            "error": "No hay campos para actualizar"
        })

    try:
        result = table.update_item(
            Key=key,
            UpdateExpression="SET " + ", ".join(updates),
            ConditionExpression="attribute_exists(product_id)",
            ExpressionAttributeNames=names,
            ExpressionAttributeValues=values,
            ReturnValues="ALL_NEW"
        )

        return response(200, {
            "message": "Producto actualizado correctamente",
            "product": result["Attributes"]
        })

    except ClientError as error:
        if error.response["Error"]["Code"] == "ConditionalCheckFailedException":
            return response(404, {
                "error": "Producto no encontrado"
            })
        raise


def delete_product(data):
    key = product_key(data)

    try:
        table.delete_item(
            Key=key,
            ConditionExpression="attribute_exists(product_id)"
        )

        return response(200, {
            "message": "Producto eliminado correctamente"
        })

    except ClientError as error:
        if error.response["Error"]["Code"] == "ConditionalCheckFailedException":
            return response(404, {
                "error": "Producto no encontrado"
            })
        raise


def stock_movement(data, movement):
    key = product_key(data)
    quantity = Decimal(str(data.get("quantity", 0)))

    if not quantity.is_finite():
        return response(400, {
            "error": "Cantidad invalida"
        })

    if quantity <= 0 or quantity != int(quantity):
        return response(400, {
            "error": "La cantidad debe ser un entero positivo"
        })

    names = {
        "#stock": "stock"
    }

    values = {
        ":qty": quantity,
        ":date": datetime.now(timezone.utc).isoformat()
    }

    condition = "attribute_exists(product_id) AND attribute_exists(#stock)"

    if movement == "in":
        expression = (
            "SET #stock = #stock + :qty, "
            "updated_at = :date"
        )
    else:
        expression = (
            "SET #stock = #stock - :qty, "
            "updated_at = :date"
        )

        condition += " AND #stock >= :qty"

    try:
        result = table.update_item(
            Key=key,
            UpdateExpression=expression,
            ConditionExpression=condition,
            ExpressionAttributeNames=names,
            ExpressionAttributeValues=values,
            ReturnValues="ALL_NEW"
        )

        product = result["Attributes"]

        low_stock = product["stock"] < product["min_stock"]

        return response(200, {
            "message": "Movimiento registrado correctamente",
            "movement": movement,
            "quantity": int(quantity),
            "low_stock": low_stock,
            "product": product
        })

    except ClientError as error:
        if error.response["Error"]["Code"] == "ConditionalCheckFailedException":
            return response(409, {
                "error": "Producto inexistente o stock insuficiente"
            })
        raise

def query_business(target_table, business_id):
    from boto3.dynamodb.conditions import Key

    if not isinstance(business_id, str) or not business_id:
        raise ValueError("Negocio obligatorio")

    params = {
        "KeyConditionExpression":
            Key("business_id").eq(business_id)
    }

    items = []

    while True:
        result = target_table.query(**params)

        items.extend(result.get("Items", []))

        if "LastEvaluatedKey" not in result:
            break

        params["ExclusiveStartKey"] = (
            result["LastEvaluatedKey"]
        )

    return items


def create_supplier(data):
    for field in ["business_id", "name", "email"]:
        value = data.get(field)

        if not isinstance(value, str) or not value.strip():
            return response(400, {
                "error": f"Campo obligatorio: {field}"
            })

    email = data["email"].strip()

    if "@" not in email or len(email) > 254:
        return response(400, {
            "error": "Correo electronico invalido"
        })

    supplier = {
        "business_id": data["business_id"],
        "supplier_id": str(uuid.uuid4()),
        "name": data["name"].strip(),
        "email": email,
        "phone": str(data.get("phone", "")),
        "address": str(data.get("address", "")),
        "created_at": datetime.now(
            timezone.utc
        ).isoformat()
    }

    suppliers_table.put_item(
        Item=supplier,
        ConditionExpression=(
            "attribute_not_exists(supplier_id)"
        )
    )

    return response(201, {
        "message": "Proveedor registrado correctamente",
        "supplier": supplier
    })


def list_suppliers(data):
    suppliers = query_business(
        suppliers_table,
        data.get("business_id")
    )

    return response(200, {
        "total": len(suppliers),
        "suppliers": suppliers
    })


def update_supplier(data):
    business_id = data.get("business_id")
    supplier_id = data.get("supplier_id")

    if not business_id or not supplier_id:
        return response(400, {
            "error": "Identificadores obligatorios"
        })

    names = {}
    values = {}
    updates = []

    for field in ["name", "email", "phone", "address"]:
        if field not in data:
            continue

        value = data[field]

        if not isinstance(value, str):
            return response(400, {
                "error": "Valor invalido"
            })

        value = value.strip()

        if field == "name" and not value:
            return response(400, {
                "error": "Nombre obligatorio"
            })

        if field == "email" and (
            "@" not in value or len(value) > 254
        ):
            return response(400, {
                "error": "Correo invalido"
            })

        names[f"#{field}"] = field
        values[f":{field}"] = value
        updates.append(f"#{field} = :{field}")

    if not updates:
        return response(400, {
            "error": "No hay campos para modificar"
        })

    try:
        result = suppliers_table.update_item(
            Key={
                "business_id": business_id,
                "supplier_id": supplier_id
            },
            UpdateExpression="SET " + ", ".join(updates),
            ConditionExpression="attribute_exists(supplier_id)",
            ExpressionAttributeNames=names,
            ExpressionAttributeValues=values,
            ReturnValues="ALL_NEW"
        )

        return response(200, {
            "message": "Proveedor actualizado",
            "supplier": result["Attributes"]
        })

    except ClientError as error:
        if error.response["Error"]["Code"] == (
            "ConditionalCheckFailedException"
        ):
            return response(404, {
                "error": "Proveedor no encontrado"
            })

        raise


def assign_supplier(data):
    key = product_key(data)

    supplier_id = data.get("supplier_id")

    if not supplier_id:
        return response(400, {
            "error": "supplier_id obligatorio"
        })

    supplier = suppliers_table.get_item(
        Key={
            "business_id": key["business_id"],
            "supplier_id": supplier_id
        },
        ConsistentRead=True
    ).get("Item")

    if not supplier:
        return response(404, {
            "error": "Proveedor no encontrado en este negocio"
        })

    try:
        result = table.update_item(
            Key=key,
            UpdateExpression="SET supplier_id = :supplier",
            ExpressionAttributeValues={
                ":supplier": supplier_id
            },
            ConditionExpression="attribute_exists(product_id)",
            ReturnValues="ALL_NEW"
        )

        return response(200, {
            "message": "Proveedor asignado correctamente",
            "product": result["Attributes"]
        })

    except ClientError as error:
        if error.response["Error"]["Code"] == (
            "ConditionalCheckFailedException"
        ):
            return response(404, {
                "error": "Producto no encontrado"
            })

        raise


def list_replenishments(data):
    orders = query_business(
        replenishment_table,
        data.get("business_id")
    )

    orders.sort(
        key=lambda order: order.get("created_at", ""),
        reverse=True
    )

    return response(200, {
        "total": len(orders),
        "orders": orders
    })


def process_action(event, context):
    try:
        action = event.get("action")

        if action == "create_supplier":
            return create_supplier(event)

        if action == "list_suppliers":
            return list_suppliers(event)

        if action == "update_supplier":
            return update_supplier(event)

        if action == "assign_supplier":
            return assign_supplier(event)

        if action == "list_replenishments":
            return list_replenishments(event)

        if action == "create_product":
            return create_product(event)

        if action == "list_products":
            return list_products(event)

        if action == "get_product":
            return get_product(event)

        if action == "update_product":
            return update_product(event)

        if action == "delete_product":
            return delete_product(event)

        if action == "stock_in":
            return stock_movement(event, "in")

        if action == "stock_out":
            return stock_movement(event, "out")

        if action == "health" or not event:
            return response(200, {
                "message": "SafeStock OK"
            })

        return response(400, {
            "error": "Accion no reconocida"
        })

    except (ValueError, TypeError, ArithmeticError):
        return response(400, {
            "error": "Datos de entrada invalidos"
        })

    except ClientError as error:
        print(error)
        return response(500, {
            "error": "Error de acceso a DynamoDB"
        })

    except Exception as error:
        print(error)
        return response(500, {
            "error": "Error interno del servidor"
        })

def handler(event, context):
    request_context = event.get("requestContext")

    # Permitir las pruebas directas desde AWS Lambda.
    # Estas invocaciones requieren permisos IAM.
    if request_context is None:
        return process_action(event, context)

    try:
        claims = (
            request_context
            .get("authorizer", {})
            .get("jwt", {})
            .get("claims", {})
        )

        if claims.get("token_use") != "id":
            return response(403, {
                "error": "Token de identidad requerido"
            })

        business_id = claims.get("custom:business_id")

        if not business_id:
            return response(403, {
                "error": "Usuario sin negocio asignado"
            })

        method = (
            request_context
            .get("http", {})
            .get("method", "")
        )

        route = event.get("routeKey", "")

        if method == "GET" and route == "GET /health":
            return response(200, {
                "message": "SafeStock OK"
            })

        if method != "POST" or route != "POST /inventory":
            return response(404, {
                "error": "Ruta no encontrada"
            })

        raw_body = event.get("body") or "{}"

        if event.get("isBase64Encoded"):
            import base64
            raw_body = base64.b64decode(
                raw_body
            ).decode("utf-8")

        data = json.loads(raw_body)

        if not isinstance(data, dict):
            return response(400, {
                "error": "Cuerpo JSON invalido"
            })

        requested_business = data.get("business_id")

        if (
            requested_business is not None
            and requested_business != business_id
        ):
            return response(403, {
                "error": "Acceso a otro negocio denegado"
            })

        data["business_id"] = business_id

        return process_action(data, context)

    except (ValueError, TypeError, UnicodeError):
        return response(400, {
            "error": "Solicitud HTTP invalida"
        })

    except Exception as error:
        print(error)

        return response(500, {
            "error": "Error interno del servidor"
        })
