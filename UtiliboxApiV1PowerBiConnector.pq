// This file contains the Data Connector logic for the Utilibox Power BI Connector.
// Users authenticate with an Energy Action issued client ID and client secret (OAuth2 client credentials),
// entered in Power BI's credential dialog. No secrets are packaged with the connector.
section UtiliboxApiV1PowerBiConnector;

token_uri = "https://identityserver.sts.identity.utilibox.tech/connect/token";
scope = "Company-Client-App";
// Access tokens are only ever sent to this base URL.
api_base_uri = "https://eaxapi.utilibox.tech/v1/";
page_size = 100;

ContentsType = type function (
    path as (type text meta [
        DataSource.Path = false,
        Documentation.FieldCaption = "API path",
        Documentation.FieldDescription = "Utilibox API v1 path, e.g. companies or sites?CompanyId=123. Full URLs starting with " & api_base_uri & " are also accepted.",
        Documentation.SampleValues = {"companies"}
    ])
) as any;

[DataSource.Kind="UtiliboxApiV1PowerBiConnector", Publish="UtiliboxApiV1PowerBiConnector.Publish"]
shared UtiliboxApiV1PowerBiConnector.Contents = Value.ReplaceType(ContentsImpl, ContentsType);

ContentsImpl = (path as text) =>
    let
        request = ResolveRequest(path),
        query = request[Query],
        accessToken = GetAccessToken(),
        hasExplicitPaging = List.ContainsAny(List.Transform(Record.FieldNames(query), Text.Lower), {"page", "count"}),
        data =
            if hasExplicitPaging then
                ApiGet(request[RelativePath], query, accessToken)
            else
                GetAllPages((page) => ApiGet(request[RelativePath], query & [Page = Text.From(page), Count = Text.From(page_size)], accessToken))
    in
        ToTable(data);

// Requests pages (Page is 0-based) until an empty page is returned. Non-list responses (single records, counts)
// are returned as-is. If a page repeats the previous one, the endpoint is ignoring Page, so paging stops.
GetAllPages = (getPage as function) =>
    let
        first = getPage(0),
        pages = List.Generate(
            () => [Page = 0, Data = first],
            each [Data] <> null,
            (state) =>
                let
                    next = getPage(state[Page] + 1),
                    isDone = not (next is list) or List.IsEmpty(next) or List.First(next) = List.First(state[Data])
                in
                    [Page = state[Page] + 1, Data = if isDone then null else next],
            each [Data]
        )
    in
        if first is list and not List.IsEmpty(first) then List.Combine(pages) else first;

// Lists of JSON objects become tables; other responses (single objects, counts) are returned unchanged.
ToTable = (data) =>
    if data is list and List.MatchesAll(data, each _ is record) then
        Table.FromRecords(data, List.Distinct(List.Combine(List.Transform(data, Record.FieldNames))), MissingField.UseNull)
    else
        data;

ApiGet = (relativePath as text, query as record, accessToken as text) =>
    let
        response = Web.Contents(api_base_uri, [
            RelativePath = relativePath,
            Query = query,
            Headers = [Authorization = "Bearer " & accessToken, Accept = "application/json"],
            ManualCredentials = true,
            ManualStatusHandling = {400, 401, 403, 404, 500}
        ]),
        buffered = Binary.Buffer(response),
        status = Value.Metadata(response)[Response.Status],
        details = [Path = relativePath, Status = status, Response = Text.Start(Text.FromBinary(buffered), 1000)],
        result =
            if status = 401 then
                error Extension.CredentialError(Credential.AccessDenied, "The Utilibox API rejected the access token. Check the client ID and secret.")
            else if status = 403 then
                error Error.Record("Utilibox.Forbidden", "This client isn't permitted to access '" & relativePath & "'. Contact Energy Action to check the client's access.", details)
            else if status = 404 then
                error Error.Record("Utilibox.NotFound", "The Utilibox API path '" & relativePath & "' wasn't found. Check the path against the API documentation.", details)
            else if status >= 400 then
                error Error.Record("Utilibox.ApiError", "The Utilibox API returned HTTP " & Text.From(status) & " for '" & relativePath & "'.", details)
            else
                Json.Document(buffered)
    in
        result;

// Converts a user-supplied path (or full API URL) into a RelativePath/Query pair under api_base_uri,
// rejecting anything that would send the access token to another host.
ResolveRequest = (path as text) as record =>
    let
        trimmed = Text.Trim(path),
        relative =
            if Text.StartsWith(trimmed, api_base_uri, Comparer.OrdinalIgnoreCase) then
                Text.Range(trimmed, Text.Length(api_base_uri))
            else if Text.Contains(trimmed, "://") or Text.Contains(trimmed, "\") then
                error Error.Record("Expression.Error", "Only Utilibox API v1 paths are supported. Enter a path such as ""companies"", or a URL starting with " & api_base_uri & ".", path)
            else
                Text.TrimStart(trimmed, "/"),
        relativePath = Text.BeforeDelimiter(relative, "?"),
        queryText = Text.AfterDelimiter(relative, "?"),
        query = if queryText = "" then [] else Uri.Parts("http://localhost/?" & queryText)[Query],
        target = Uri.Parts(api_base_uri & relativePath),
        base = Uri.Parts(api_base_uri),
        isValid = relativePath <> ""
            and target[Scheme] = base[Scheme]
            and target[Host] = base[Host]
            and target[Port] = base[Port]
            and not List.Contains(Text.Split(relativePath, "/"), "..")
    in
        if isValid then
            [RelativePath = relativePath, Query = query]
        else
            error Error.Record("Expression.Error", "Invalid Utilibox API v1 path. Enter a path such as ""companies"".", path);


// Data Source Kind description
UtiliboxApiV1PowerBiConnector= [
    // Makes a real authenticated call (one record only) so the gateway validates the credential.
    TestConnection = (dataSourcePath) => { "UtiliboxApiV1PowerBiConnector.Contents", "companies?Page=0&Count=1" },
    Authentication = [
        UsernamePassword = [
            UsernameLabel = Extension.LoadString("ClientIdLabel"),
            PasswordLabel = Extension.LoadString("ClientSecretLabel"),
            Label = Extension.LoadString("AuthenticationLabel")
        ]
    ],
    Label = Extension.LoadString("DataSourceLabel")
];

// Data Source UI publishing description
UtiliboxApiV1PowerBiConnector.Publish = [
    Beta = true,
    Category = "Other",
    ButtonText = { Extension.LoadString("ButtonTitle"), Extension.LoadString("ButtonHelp") },
    LearnMoreUrl = "https://eaxapi.utilibox.tech/v1/swagger/index.html",
    SourceImage = UtiliboxApiV1PowerBiConnector.Icons,
    SourceTypeImage = UtiliboxApiV1PowerBiConnector.Icons
];

// Exchanges the client ID/secret from the Power BI credential for an access token (client credentials grant).
// A new token is requested for each evaluation, so there is no refresh token to manage.
GetAccessToken = () as text =>
    let
        credential = Extension.CurrentCredential(),
        tokenResponse = Web.Contents(token_uri, [
            Content = Text.ToBinary(Uri.BuildQueryString([
                grant_type = "client_credentials",
                client_id = credential[Username],
                client_secret = credential[Password],
                scope = scope
            ])),
            Headers = [
                #"Content-Type" = "application/x-www-form-urlencoded",
                Accept = "application/json"
            ],
            ManualCredentials = true,
            ManualStatusHandling = {400, 401}
        ]),
        status = Value.Metadata(tokenResponse)[Response.Status],
        body = try Json.Document(tokenResponse) otherwise [],
        errorCode = Record.FieldOrDefault(body, "error", null),
        description = Record.FieldOrDefault(body, "error_description", null),
        message = "Utilibox sign-in failed (" & Text.From(Record.FieldOrDefault(body, "error", "HTTP " & Text.From(status))) & ")"
            & (if description <> null then ": " & description else "") & ".",
        result =
            if List.Contains({"invalid_client", "unauthorized_client"}, errorCode) then
                error Extension.CredentialError(Credential.AccessDenied, message & " Check the client ID and secret.")
            else if errorCode = "invalid_scope" then
                error Error.Record("Utilibox.TokenError", message & " The client must be granted the " & scope & " scope by Energy Action.", body)
            else if errorCode <> null or status >= 400 or not Record.HasFields(body, "access_token") then
                error Error.Record("Utilibox.TokenError", message, body)
            else
                body[access_token]
    in
        result;


UtiliboxApiV1PowerBiConnector.Icons = [
    Icon16 = { Extension.Contents("UtiliboxApiV1PowerBiConnector16.png"), Extension.Contents("UtiliboxApiV1PowerBiConnector20.png"), Extension.Contents("UtiliboxApiV1PowerBiConnector24.png"), Extension.Contents("UtiliboxApiV1PowerBiConnector32.png") },
    Icon32 = { Extension.Contents("UtiliboxApiV1PowerBiConnector32.png"), Extension.Contents("UtiliboxApiV1PowerBiConnector40.png"), Extension.Contents("UtiliboxApiV1PowerBiConnector48.png"), Extension.Contents("UtiliboxApiV1PowerBiConnector64.png") }
];