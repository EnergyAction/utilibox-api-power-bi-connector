# utilibox-api-power-bi-connector
A custom Power BI connector for the Utilibox API v1. It authenticates with an Energy Action issued client ID and client secret using the OAuth2 client credentials flow. The credentials are entered in Power BI's credential dialog and stored by Power BI; no secrets are packaged with the connector.

## Using the connector
1. Request a Utilibox API v1 `client id` and `client secret` from Energy Action. The client must be allowed the `client_credentials` grant and the `Company-Client-App` scope.
2. Download the unsigned `.mez` from the [latest release](https://github.com/EnergyAction/utilibox-api-power-bi-connector/releases/latest). For production, have your IT team sign it and install the resulting `.pqx` in your Power BI Desktop "Custom Connectors" directory (usually `<user>/Documents/Power BI Desktop/Custom Connectors`). See [Trusting the connector](#trusting-the-connector).
3. In Power BI, select "Get data from another source", search for "Utilibox" and select `UtiliboxApiV1PowerBiConnector`.
4. Enter an API path, for example `companies` or `sites?CompanyId=123`. Full URLs starting with `https://eaxapi.utilibox.tech/v1/` are also accepted, e.g.
   `= UtiliboxApiV1PowerBiConnector.Contents("companies")`
5. When prompted for credentials, choose **Client credentials** and enter the client ID and client secret.

For endpoints please visit the V1 documentation: https://eaxapi.utilibox.tech/v1/swagger/index.html

### Behaviour
- Requests can only be made to `https://eaxapi.utilibox.tech/v1/`. Other hosts are rejected so the access token is never sent elsewhere.
- List endpoints are paged automatically (`Page` from 0, 100 records per page) until an empty page is returned. To fetch a single page instead, include `Page` and/or `Count` in the path, e.g. `companies?Page=0&Count=100`.
- Lists of objects are returned as tables; other responses (single objects, counts) are returned as records or values.
- A new access token is requested on each refresh, so scheduled refreshes don't expire.

### Upgrading from the previous (sign-in) version
- Existing reports must re-enter credentials: the connector now uses **Client credentials** instead of interactive sign-in.
- Results from list endpoints are now tables. Remove any `Table.FromList`/"To Table" steps that converted the old list output.
- Calls without a path (`Contents()`/`Contents(null)`) are no longer supported.
- Need the old connector? It's available as release [v0.1.0](https://github.com/EnergyAction/utilibox-api-power-bi-connector/releases/tag/v0.1.0).

## Trusting the connector
The release is unsigned; Energy Action does not currently provide a signed `.pqx`. For production, your IT team can sign the downloaded `.mez` with an organisation-controlled certificate, including a self-signed certificate, and trust that certificate without lowering Power BI Desktop's recommended security setting:

1. Follow [Microsoft's signing instructions](https://learn.microsoft.com/en-us/power-query/handling-connector-signing) to install MakePQX, **pack** the `.mez` into a `.pqx`, then **sign** and **verify** the `.pqx`. Keep the certificate's private key and password secure.

   With a self-signed certificate, `verify` may report `UntrustedRoot` unless the certificate is also in the machine's trusted root store.

2. Install the signed `.pqx` in the Custom Connectors directory. An administrator must add the signing certificate's thumbprint to the `TrustedCertificateThumbprints` (`REG_MULTI_SZ`) value under `HKEY_LOCAL_MACHINE\Software\Policies\Microsoft\Power BI Desktop` on each Power BI Desktop machine, as described in [Microsoft's trust instructions](https://learn.microsoft.com/en-us/power-bi/connect-data/desktop-trusted-third-party-connectors).

IT must trust the new thumbprint if the signing certificate changes. Signing confirms the package has not changed since it was signed; it does not independently verify the source of the unsigned `.mez`.

Only on development machines, you may instead set `File > Options and settings > Options > Security > Data Extensions` to `(Not Recommended) Allow any extension to load without validation or warning` and restart Power BI Desktop.

## Using the connector with an on-premises data gateway
1. Install a standard Power BI gateway: https://learn.microsoft.com/en-us/data-integration/gateway/service-gateway-install#download-and-install-a-standard-gateway
2. Copy the connector to a folder the gateway service account (by default `NT SERVICE\PBIEgwService`) can read, and give it read permissions.
3. In the gateway app, point "Connectors" at that folder.
4. In the Power BI service gateway cluster settings, enable custom connectors, then add a data source connection for the connector using **Client credentials**. The gateway validates the credentials by fetching one record from `companies`.

As far as we know, Power BI Dataflows Gen1 don't support custom connectors. For those, call the API from a blank query using the client credentials flow.

## Developing the connector
1. Install VS Code and the Power Query SDK extension: https://marketplace.visualstudio.com/items?itemName=PowerQuery.vscode-powerquery-sdk
2. Clone this repository and open its root folder in VS Code.
3. Run the **Set credential** command, choose `UsernamePassword`, and enter the client ID as the username and the client secret as the password. Never commit credentials to this repository.
4. Run **TestConnection** to build `bin/AnyCPU/Debug/UtiliboxApiV1PowerBiConnector.mez` and test the connection. A successful run looks like:
```
[Info]	TestConnection result {
    "Details": "UtiliboxApiV1PowerBiConnector.Contents(\"companies?Page=0&Count=1\")",
    "Message": "TestConnection succeeded",
    "Status": "Success"
}
```
5. Edit `UtiliboxApiV1PowerBiConnector.query.pq` to try other paths.