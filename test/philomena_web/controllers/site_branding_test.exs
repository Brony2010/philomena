defmodule PhilomenaWeb.SiteBrandingTest do
  use PhilomenaWeb.ConnCase, async: false

  import Philomena.ImagesFixtures
  import Philomena.UsersFixtures

  describe "configured site identity" do
    test "uses the configured name in the page header", %{conn: conn} do
      original_name = Application.fetch_env!(:philomena, :site_name)
      Application.put_env(:philomena, :site_name, "Second Site")

      on_exit(fn ->
        Application.put_env(:philomena, :site_name, original_name)
      end)

      conn = get(conn, ~p"/sessions/new")
      html = html_response(conn, 200)

      assert html =~ "Second Site"
      assert html =~ ~s(href="/opensearch.xml" rel="search" title="Second Site")
    end

    test "uses the configured contact email on the deactivation page", %{conn: conn} do
      original_email = Application.fetch_env!(:philomena, :site_contact_email)
      Application.put_env(:philomena, :site_contact_email, "help@example.test")

      on_exit(fn ->
        Application.put_env(:philomena, :site_contact_email, original_email)
      end)

      conn = log_in_user(conn, confirmed_user_fixture())
      conn = get(conn, ~p"/deactivations")
      html = html_response(conn, 200)

      assert html =~ ~s(href="mailto:help@example.test")
    end

    test "renders escaped identity and the configured public origin in OpenSearch", %{conn: conn} do
      original_name = Application.fetch_env!(:philomena, :site_name)
      Application.put_env(:philomena, :site_name, "Test & <Booru>")

      on_exit(fn ->
        Application.put_env(:philomena, :site_name, original_name)
      end)

      conn = get(conn, "/opensearch.xml")
      body = response(conn, 200)

      assert [content_type] = get_resp_header(conn, "content-type")
      assert content_type =~ "application/opensearchdescription+xml"

      assert body =~ "<ShortName>Test &amp; &lt;Booru&gt;</ShortName>"
      assert body =~ "http://localhost:4002/search"
      assert body =~ "http://localhost:4002/images/phoenix.svg"
      assert body =~ ~s(type="image/svg+xml")
    end

    test "uses the configured ICO favicon type in HTML and OpenSearch", %{conn: conn} do
      original_url = Application.fetch_env!(:philomena, :site_favicon_url)
      Application.put_env(:philomena, :site_favicon_url, "/favicon.ico")

      on_exit(fn ->
        Application.put_env(:philomena, :site_favicon_url, original_url)
      end)

      conn = get(conn, ~p"/sessions/new")
      html = html_response(conn, 200)

      assert html =~ ~s(href="/favicon.ico")
      assert html =~ ~s(type="image/x-icon")

      conn = get(build_conn(), "/opensearch.xml")
      body = response(conn, 200)

      assert body =~ ~s(<Image width="64" height="64" type="image/x-icon">)
      assert body =~ "http://localhost:4002/favicon.ico"
    end

    test "uses the configured name in oEmbed while preserving legacy fields", %{conn: conn} do
      original_name = Application.fetch_env!(:philomena, :site_name)
      Application.put_env(:philomena, :site_name, "Test Booru")

      on_exit(fn ->
        Application.put_env(:philomena, :site_name, original_name)
      end)

      image = image_fixture(tags: "safe")
      url = "https://derpibooru.org/images/#{image.id}"

      conn = get(conn, ~p"/api/v1/json/oembed?url=#{url}")
      body = json_response(conn, 200)

      assert body["provider_name"] == "Test Booru"
      assert body["title"] == "##{image.id} - safe - Test Booru"
      assert body["derpibooru_id"] == image.id
    end
  end
end
