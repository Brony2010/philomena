defmodule Philomena.Users.Password do
  def hash_pwd_salt(password, opts \\ []) do
    Bcrypt.hash_pwd_salt(<<password::binary, password_pepper()::binary>>, opts)
  end

  def verify_pass(password, stored_hash) do
    if legacy_shimmie_hash?(stored_hash) do
      Bcrypt.verify_pass(password, String.replace_prefix(stored_hash, "$2y$", "$2b$"))
    else
      Bcrypt.verify_pass(<<password::binary, password_pepper()::binary>>, stored_hash)
    end
  end

  def legacy_shimmie_hash?(stored_hash) when is_binary(stored_hash),
    do: String.starts_with?(stored_hash, "$2y$")

  def legacy_shimmie_hash?(_stored_hash), do: false

  defp password_pepper do
    Application.get_env(:philomena, :password_pepper)
  end
end
