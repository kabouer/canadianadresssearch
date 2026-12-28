# Set up Microsoft Foundry and Azure AI Search for Canadian addresses

This guide sets up the Azure resources for a web application that searches addresses stored in Azure Database for MySQL using a single text box.

## Architecture

```text
JavaScript page
    |
    | HTTPS: search text
    v
Backend API
    |-- Azure AI Search: find matching address records
    |-- Microsoft Foundry model: optionally interpret difficult queries
    `-- Azure Database for MySQL: source of truth

MySQL changes --> background indexing worker --> Azure AI Search
```

The search service returns existing records; the model does not create or validate addresses. The backend holds credentials and enforces authorization. The browser does not connect directly to MySQL, Foundry, or the search index.

## 1. Prerequisites

- An Azure subscription with permission to create resources and assign roles.
- An Azure Database for MySQL Flexible Server, or permission to create one.
- An address table with a stable unique ID and the components you want to search.
- The [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) and `curl` for the optional command-line examples.
- A region and subscription that support the desired Foundry model and its deployment. Check current availability and quota before choosing a region.

Choose resource names and a region, for example:

| Resource | Example |
|---|---|
| Resource group | `rg-address-search` |
| Foundry resource / project | `foundry-address` / `address-project` |
| Azure AI Search service | `search-address-example` |
| Search index | `addresses` |
| MySQL Flexible Server | `mysql-address-example` |

Names must meet each service's rules and, where required, be globally unique. Portal labels and model availability can change.

## 2. Create a resource group

1. Sign in to the [Azure portal](https://portal.azure.com/).
2. Open **Resource groups** and select **Create**.
3. Choose the subscription, enter a resource group name, and choose a region.
4. Select **Review + create**, then **Create**.

Choose regions and network settings that meet your organization's data residency and privacy requirements. Verify where prompts, search data, logs, backups, and monitoring data are stored; merely choosing a Canadian resource region does not establish compliance.

## 3. Create a Microsoft Foundry project

1. Open [Microsoft Foundry](https://ai.azure.com/) and sign in to the correct tenant and subscription.
2. Create a new project. When prompted, create or select a Foundry resource, and choose the subscription, resource group, and supported region.
3. Name the project and create it. Azure may ask you to create or select supporting resources and configure networking.
4. Open the project and note its **project endpoint** from the project overview.

Depending on the portal experience, the resource may also be created in the Azure portal before creating a project in Foundry. Use the actual endpoint shown for the selected API or SDK; a project endpoint and a model inference endpoint are not necessarily interchangeable.

### Deploy a model

1. In the project, open the **model catalog** and select a model that supports the desired structured-output capabilities in your region. Consider **GPT-5 mini** for JSON-schema structured outputs. A [regional availability snapshot](https://github.com/JinLee794/foundry-model-availability-notifications/blob/3feda4be69dbcd0b7f554099c95bf59a0f45ea74/docs/models/gpt-5-mini.md) from October 2026 lists Canada East for Global and provisioned deployments and a retirement date of February 9, 2027. Verify current availability, quota, and lifecycle in Foundry. Global deployments may process data outside Canada; check the deployment type's data residency terms.
2. Select **Deploy** and choose an available deployment type and quota.
3. Assign a deployment name, such as `address-parser`, and complete the deployment.
4. Open the deployment or its playground. Send a synthetic test query, for example:

   ```text
   Extract any street, municipality, province and postal code from:
   123 rue Exemple, Montréal QC H2X 1Y4
   Return unknown fields as null.
   ```

5. Record the deployment name and the endpoint and API version shown in the model's **code** or **consume** instructions. Configure the backend with those values.

For production, use the model's supported structured-output or JSON-schema feature, validate the response on the server, and treat extracted components as *search hints*. A model response is not proof that an address exists or is deliverable. Use Foundry only as a fallback for difficult searches if ordinary search meets your latency and accuracy needs.

## 4. Create an Azure AI Search service

1. In the Azure portal, search for **Azure AI Search** and select **Create**.
2. Choose the subscription and resource group, give the service a unique name, and choose a supported region.
3. Select a pricing tier based on expected index size, query volume, availability, and required networking features. Confirm current limits and pricing before deploying.
4. Configure networking and authentication according to your security requirements. Create the service.
5. On the service **Overview** page, note the URL, such as `https://search-address-example.search.windows.net`.

The search service is separate from the Foundry project. The backend calls both services; linking a search resource inside Foundry is not required for this design.

## 5. Prepare the MySQL data

Each address needs a stable identifier and a display string. For example:

| Field | Example |
|---|---|
| `id` | `1001` |
| `display_address` | `Unit 2, 123 rue Exemple, Montréal, QC H2X 1Y4` |
| `unit` | `2` |
| `street_number` | `123` |
| `street_name` | `rue Exemple` |
| `city` | `Montréal` |
| `province` | `QC` |
| `postal_code` | `H2X 1Y4` |

These are illustrative values, not a verified address. Preserve original values and unit numbers. If you also store normalized values, keep them separate from the originals. Account for Canadian addresses that do not fit a street-number pattern, such as rural routes and PO boxes.

## 6. Create the search index

1. Open the Azure AI Search service in the Azure portal.
2. Under **Search management**, open **Indexes** and select **Add index**.
3. Name it `addresses` and create fields similar to the following:

| Index field | Type | Important attributes |
|---|---|---|
| `id` | `Edm.String` | **Key**, retrievable; use the stable MySQL ID |
| `displayAddress` | `Edm.String` | Searchable, retrievable |
| `unit` | `Edm.String` | Searchable, retrievable |
| `streetNumber` | `Edm.String` | Searchable, retrievable |
| `streetName` | `Edm.String` | Searchable, retrievable |
| `city` | `Edm.String` | Searchable, retrievable |
| `province` | `Edm.String` | Searchable, filterable, retrievable |
| `postalCode` | `Edm.String` | Searchable, retrievable |
| `postalCodeCompact` | `Edm.String` | Searchable, retrievable; uppercase without spaces |

4. Add a **suggester**, for example `addressSuggester`, with `displayAddress` as a source field. Use the portal's index JSON editor if the form does not expose suggesters. Searchable suggester fields have analyzer restrictions; use a supported analyzer.
5. Save the index.

For a multi-tenant application, also index an appropriate tenant or access-control identifier as a filterable field. The backend must apply authorization filters to every search and independently authorize the selected MySQL record. Do not let the client choose its own security filter.

The basic index is a starting point, not a guarantee of matching every Canadian format. Test French and English names, accents, abbreviations, unit numbers, partial postal codes, and postal codes with and without spaces. Configure and evaluate analyzers, normalized fields, and matching rules to meet your requirements. A suggester alone does not provide complete typo tolerance or address validation.

## 7. Load addresses into the index

Azure AI Search is a separate index; creating it does not automatically copy rows from MySQL. Implement a backend indexing worker that:

1. Reads existing MySQL addresses in batches and maps each row to an index document.
2. Pushes documents to the search index using the Azure AI Search SDK or REST API.
3. Captures subsequent inserts, updates, and deletes. A transactional outbox written with the MySQL change is one reliable approach.
4. Retries failed operations, checks individual document results, handles deletes, and periodically reconciles the index against MySQL.

For an initial manual test, use your indexing worker or the REST API to upload a synthetic document with the fields above. For example, an indexing request body can contain:

```json
{
  "value": [
    {
      "@search.action": "mergeOrUpload",
      "id": "1001",
      "displayAddress": "Unit 2, 123 rue Exemple, Montréal, QC H2X 1Y4",
      "unit": "2",
      "streetNumber": "123",
      "streetName": "rue Exemple",
      "city": "Montréal",
      "province": "QC",
      "postalCode": "H2X 1Y4",
      "postalCodeCompact": "H2X1Y4"
    }
  ]
}
```

Send that body to the index documents upload endpoint using an Azure AI Search SDK or the REST API and an authorized backend identity. Consult the current [document indexing API](https://learn.microsoft.com/rest/api/searchservice/documents/) for the supported API version and authentication options. Indexing is asynchronous from the user's perspective: a newly saved address can take time to appear.

## 8. Configure backend access

1. Run the backend and indexing worker on an Azure service such as App Service, Azure Functions, or Container Apps.
2. Enable a **managed identity** for each workload where supported.
3. Grant the backend only the required search data-reading role, and grant the indexing worker the appropriate search data-writing role. Creating or changing index definitions requires separate management permissions. Check the [Azure AI Search role documentation](https://learn.microsoft.com/azure/search/search-security-rbac) for the exact operations allowed by each role.
4. Grant the backend identity the appropriate Foundry model-inference permissions for the chosen resource and API. Follow the deployment's current authentication guidance.
5. Configure secure MySQL connectivity and least-privilege database access. Use managed identity where supported by your MySQL configuration; otherwise store credentials in Azure Key Vault.
6. Store non-secret configuration—search URL, index name, model endpoint, and deployment name—in backend configuration. Never place service credentials in JavaScript or commit them to source control.

When using private networking or restricted firewalls, configure DNS, routing, and access for all participating services and administrators. Role assignments can take time to propagate.

## 9. Implement the single-box search flow

1. Add an accessible text input and suggestion list to the web page.
2. After the user stops typing briefly—for example, 300 ms—call the authenticated backend endpoint `GET /api/addresses?q=...`. Cancel or ignore stale requests.
3. Have the backend validate the input, enforce authorization, and query Azure AI Search. Use the suggester for prefix suggestions and additional search queries or normalized fields as needed for postal codes and other formats.
4. Return a limited list such as `{ id, displayAddress }`. Display the suggestions with keyboard navigation and meaningful unit information.
5. When the user selects an item, fetch the current MySQL record by ID through the backend. Recheck authorization and handle a deleted or changed record.
6. If ordinary search has poor results, optionally send the query to the Foundry model. Validate the returned components and use them to perform another authorized search. Return only actual indexed records; show **No matching addresses** if none are found.

Define timeouts and handle service failures explicitly. An unavailable model should not prevent ordinary search from working. Minimize personal address data sent to the model and avoid logging full queries unless your privacy policy allows it.

## 10. Verify the setup

- Confirm the model deployment answers a synthetic query and the backend can authenticate to it.
- Confirm indexed sample documents appear in Search explorer and can be retrieved by the backend.
- Test partial input, French and English names, accented and unaccented input, postal codes with and without spaces, and distinct unit numbers.
- Test a MySQL insert, update, and delete through to the index, including retry and reconciliation behavior.
- Test empty results, authorization boundaries, stale index records, and unavailable Search or Foundry services.
- Measure search latency, fallback rate, indexing lag, and costs before enabling the model fallback broadly.

## Scope and next decision

This setup searches **addresses stored in your MySQL database**. If users must find or verify addresses not already stored, add a separate Canadian address lookup or validation provider and review its coverage, licensing, privacy, and data-residency terms.
