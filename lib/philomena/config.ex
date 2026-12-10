defmodule Philomena.Config do
  def get(key) do
    Application.get_env(:philomena, :config)[key]
  end

  def site_name, do: Application.fetch_env!(:philomena, :site_name)
  def site_description, do: Application.fetch_env!(:philomena, :site_description)
  def site_contact_email, do: Application.get_env(:philomena, :site_contact_email)
  def site_favicon_url, do: Application.fetch_env!(:philomena, :site_favicon_url)

  def site_favicon_mime_type do
    favicon_path = URI.parse(site_favicon_url()).path || ""

    case favicon_path |> Path.extname() |> String.downcase() do
      ".ico" ->
        "image/x-icon"

      ".svg" ->
        "image/svg+xml"

      extension ->
        raise ArgumentError, "unsupported favicon file extension: #{inspect(extension)}"
    end
  end

  def site_theme_color, do: Application.fetch_env!(:philomena, :site_theme_color)

  def site_default_theme do
    theme = Application.fetch_env!(:philomena, :site_default_theme)

    if theme in Philomena.Users.Settings.themes() do
      theme
    else
      raise ArgumentError, "unsupported site default theme: #{inspect(theme)}"
    end
  end
end
