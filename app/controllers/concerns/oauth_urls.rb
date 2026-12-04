# Absolute URLs for the OAuth authorization server and the MCP resource.
# Production sits behind TLS-terminating proxies with assume_ssl, so
# request.base_url is the public https origin.
module OauthUrls
  private

  def issuer = request.base_url
  def mcp_resource_url = "#{issuer}/mcp"
  def resource_metadata_url = "#{issuer}/.well-known/oauth-protected-resource/mcp"
end
