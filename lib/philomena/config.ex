defmodule Philomena.Config do
  def get(key) do
    Application.get_env(:philomena, :config)[key]
  end

  def site_name, do: Application.fetch_env!(:philomena, :site_name)
  def site_description, do: Application.fetch_env!(:philomena, :site_description)
  def site_contact_email, do: Application.get_env(:philomena, :site_contact_email)
  def site_favicon_url, do: Application.fetch_env!(:philomena, :site_favicon_url)
  def site_theme_color, do: Application.fetch_env!(:philomena, :site_theme_color)
end
