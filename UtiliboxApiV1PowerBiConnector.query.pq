// Use this file to write queries to test your data connector
let
    result = UtiliboxApiV1PowerBiConnector.Contents("companies?Page=0&Count=1")
in
    result
