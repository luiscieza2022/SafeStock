const CONFIG = {
    region: "us-east-2",
    clientId: "5itb760b21o598greo2cjsmr5l",
    apiUrl: "https://hm9sqd91wj.execute-api.us-east-2.amazonaws.com/dev"
};

let token = null;
let products = [];
let busy = false;

const $ = id => document.getElementById(id);

function message(id, text, error = false) {
    const element = $(id);

    element.textContent = text;

    element.className = error
        ? "message-error"
        : "message-success";
}

function money(value) {
    return "S/ " + Number(value).toFixed(2);
}

async function login(email, password) {
    const result = await fetch(
        `https://cognito-idp.${CONFIG.region}.amazonaws.com/`,
        {
            method: "POST",
            headers: {
                "Content-Type": "application/x-amz-json-1.1",
                "X-Amz-Target":
                    "AWSCognitoIdentityProviderService.InitiateAuth"
            },
            body: JSON.stringify({
                AuthFlow: "USER_PASSWORD_AUTH",
                ClientId: CONFIG.clientId,
                AuthParameters: {
                    USERNAME: email,
                    PASSWORD: password
                }
            })
        }
    );

    const data = await result.json();

    if (!result.ok) {
        throw new Error(
            data.message || "No se pudo iniciar sesión"
        );
    }

    if (!data.AuthenticationResult?.IdToken) {
        throw new Error(
            "El usuario requiere completar otro paso de autenticación"
        );
    }

    token = data.AuthenticationResult.IdToken;
}

async function apiRequest(action, data = {}) {
    if (!token) {
        throw new Error("Debes iniciar sesión");
    }

    const result = await fetch(
        `${CONFIG.apiUrl}/inventory`,
        {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
                "Authorization": `Bearer ${token}`
            },
            body: JSON.stringify({
                ...data,
                action
            })
        }
    );

    const response = await result.json();

    if (result.status === 401) {
        logout();
        throw new Error("La sesión ha expirado");
    }

    if (!result.ok) {
        throw new Error(
            response.error ||
            response.message ||
            `Error HTTP ${result.status}`
        );
    }

    return response;
}

async function loadProducts() {
    const data = await apiRequest("list_products");

    products = data.products || [];

    $("business-name").textContent =
        data.business_id;

    updateDashboard();
    renderProducts();
}

function updateDashboard() {
    $("total-products").textContent =
        products.length;

    $("total-stock").textContent =
        products.reduce(
            (total, p) => total + Number(p.stock),
            0
        );

    $("low-stock").textContent =
        products.filter(
            p => Number(p.stock) < Number(p.min_stock)
        ).length;

    const value = products.reduce(
        (total, p) =>
            total + Number(p.price) * Number(p.stock),
        0
    );

    $("inventory-value").textContent = money(value);
}

function cell(row, value) {
    const td = document.createElement("td");

    td.textContent = String(value ?? "");

    row.appendChild(td);

    return td;
}

function actionButton(parent, text, style, action) {
    const button = document.createElement("button");

    button.textContent = text;
    button.className = style;

    button.addEventListener("click", () => {
        if (!busy) action();
    });

    parent.appendChild(button);
}

function renderProducts() {
    const tbody = $("product-table");

    tbody.replaceChildren();

    const search = $("search").value.toLowerCase();

    const filtered = products.filter(p =>
        `${p.name} ${p.category}`
            .toLowerCase()
            .includes(search)
    );

    if (filtered.length === 0) {
        const row = tbody.insertRow();
        const td = cell(row, "No hay productos registrados");

        td.colSpan = 7;

        return;
    }

    filtered.forEach(p => {
        const row = tbody.insertRow();

        cell(row, p.name);
        cell(row, p.category);
        cell(row, money(p.price));
        cell(row, p.stock);
        cell(row, p.min_stock);

        const statusCell = cell(row, "");
        const status = document.createElement("span");

        const low =
            Number(p.stock) < Number(p.min_stock);

        status.className = low
            ? "status low"
            : "status";

        status.textContent = low
            ? "Stock bajo"
            : "Disponible";

        statusCell.appendChild(status);

        const actions = cell(row, "");

        actions.className = "actions";

        actionButton(
            actions,
            "Editar",
            "edit",
            () => editProduct(p)
        );

        actionButton(
            actions,
            "+ Entrada",
            "",
            () => movement(p.product_id, "stock_in")
        );

        actionButton(
            actions,
            "- Salida",
            "out",
            () => movement(p.product_id, "stock_out")
        );

        actionButton(
            actions,
            "Eliminar",
            "delete",
            () => deleteProduct(p)
        );
    });
}

function editProduct(p) {
    $("edit-id").value = p.product_id;

    $("name").value = p.name;
    $("category").value = p.category;
    $("price").value = p.price;
    $("stock").value = p.stock;
    $("min-stock").value = p.min_stock;

    $("stock").disabled = true;

    $("form-title").textContent = "Editar producto";

    $("product-form").scrollIntoView({
        behavior: "smooth"
    });
}

function resetForm() {
    $("product-form").reset();
    $("edit-id").value = "";
    $("stock").disabled = false;
    $("form-title").textContent = "Registrar producto";
}

async function runOperation(operation) {
    if (busy) return;

    busy = true;

    try {
        await operation();
    } catch (error) {
        if (token) {
            message("app-message", error.message, true);
        } else {
            message("login-message", error.message, true);
        }
    } finally {
        busy = false;
    }
}

async function movement(productId, action) {
    const input = prompt("Cantidad de unidades:");

    if (input === null) return;

    const quantity = Number(input);

    if (!Number.isSafeInteger(quantity) || quantity <= 0) {
        message(
            "app-message",
            "Introduce una cantidad entera positiva.",
            true
        );

        return;
    }

    await runOperation(async () => {
        const result = await apiRequest(action, {
            product_id: productId,
            quantity
        });

        await loadProducts();

        message(
            "app-message",
            result.low_stock
                ? "Movimiento registrado. Atención: stock bajo."
                : "Movimiento registrado correctamente."
        );
    });
}

async function deleteProduct(product) {
    if (!confirm(`¿Eliminar ${product.name}?`)) {
        return;
    }

    await runOperation(async () => {
        await apiRequest("delete_product", {
            product_id: product.product_id
        });

        resetForm();

        await loadProducts();

        message(
            "app-message",
            "Producto eliminado correctamente."
        );
    });
}

function logout() {
    token = null;
    products = [];

    $("app-screen").hidden = true;
    $("login-screen").hidden = false;

    $("product-table").replaceChildren();
    $("business-name").textContent = "";
    $("search").value = "";

    $("login-form").reset();

    resetForm();
    updateDashboard();

    message("app-message", "");
    message("login-message", "");
}

$("login-form").addEventListener("submit", async event => {
    event.preventDefault();

    if (busy) return;

    const button =
        event.target.querySelector("button");

    button.disabled = true;

    message("login-message", "Iniciando sesión...");

    await runOperation(async () => {
        try {
            await login(
                $("email").value,
                $("password").value
            );

            $("password").value = "";

            await loadProducts();

            $("login-screen").hidden = true;
            $("app-screen").hidden = false;

            message("login-message", "");
        } catch (error) {
            token = null;
            throw error;
        }
    });

    button.disabled = false;
});

$("product-form").addEventListener("submit", async event => {
    event.preventDefault();

    const id = $("edit-id").value;

    const data = {
        name: $("name").value.trim(),
        category: $("category").value.trim(),
        price: Number($("price").value),
        min_stock: Number($("min-stock").value)
    };

    await runOperation(async () => {
        if (id) {
            await apiRequest("update_product", {
                ...data,
                product_id: id
            });
        } else {
            await apiRequest("create_product", {
                ...data,
                stock: Number($("stock").value)
            });
        }

        resetForm();

        await loadProducts();

        message(
            "app-message",
            "Producto guardado correctamente."
        );
    });
});

$("refresh-button").addEventListener("click", () =>
    runOperation(loadProducts)
);

$("logout-button").addEventListener("click", () => {
    if (!busy) logout();
});

$("cancel-edit").addEventListener("click", resetForm);

$("search").addEventListener("input", renderProducts);
