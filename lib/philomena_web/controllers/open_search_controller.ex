defmodule PhilomenaWeb.OpenSearchController do
  use PhilomenaWeb, :controller

  def index(conn, _params) do
    site_name = Philomena.Config.site_name()
    base_url = PhilomenaWeb.Endpoint.url() <> "/"
    favicon_url = URI.merge(base_url, Philomena.Config.site_favicon_url()) |> URI.to_string()
    favicon_mime_type = Philomena.Config.site_favicon_mime_type()
    search_url = URI.merge(base_url, "/search") |> URI.to_string()

    body = """
    <OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
      <ShortName>#{site_name |> String.slice(0, 16) |> xml_escape()}</ShortName>
      <Description>#{site_name |> xml_escape()} image search</Description>
      <InputEncoding>UTF-8</InputEncoding>
      <Image width="64" height="64" type="#{xml_escape(favicon_mime_type)}">#{xml_escape(favicon_url)}</Image>
      <Url type="text/html" method="get" template="#{xml_escape(search_url)}">
        <Param name="q" value="{searchTerms}"/>
      </Url>
    </OpenSearchDescription>
    """

    conn
    |> put_resp_content_type("application/opensearchdescription+xml")
    |> send_resp(:ok, body)
  end

  defp xml_escape(value) do
    value
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end
end
