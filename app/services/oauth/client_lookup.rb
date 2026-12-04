require "resolv"

module Oauth
  # Resolves an OAuth client_id to an OauthClient.
  #
  # * An https URL is a Client ID Metadata Document (CIMD): ChatGPT identifies
  #   itself with https://chatgpt.com/oauth/client.json. We fetch the JSON
  #   document (cached for a day) and trust only the redirect_uris it lists.
  # * Anything else must have come from dynamic client registration
  #   (/oauth/register), for clients that don't support CIMD.
  #
  # Fetching a URL a stranger chose is an SSRF risk, so the fetch is https
  # only, refuses private/loopback addresses, pins the resolved address,
  # follows no redirects, and caps size and time.
  class ClientLookup
    class Invalid < StandardError; end

    REFRESH_AFTER = 1.day
    MAX_BYTES = 20_000
    TIMEOUT = 5
    CARRIER_NAT = IPAddr.new("100.64.0.0/10")

    def self.call(client_id)
      new(client_id.to_s).call
    end

    # Tests swap the resolver (WebMock can't fake DNS).
    class_attribute :resolver, default: ->(host) { Resolv.getaddresses(host) }

    def self.resolve(host)
      resolver.call(host)
    end

    def initialize(client_id)
      @client_id = client_id
    end

    def call
      raise Invalid, "client_id is missing" if @client_id.blank?
      return OauthClient.find_by(client_id: @client_id, registered: true) || raise(Invalid, "unknown client") unless metadata_url?

      client = OauthClient.find_or_initialize_by(client_id: @client_id)
      refresh!(client) if client.new_record? || client.fetched_at.nil? || client.fetched_at < REFRESH_AFTER.ago
      client
    end

    private

    def metadata_url?
      uri = URI.parse(@client_id)
      uri.is_a?(URI::HTTPS) && uri.host.present? && uri.path.present? && uri.path != "/"
    rescue URI::InvalidURIError
      false
    end

    def refresh!(client)
      doc = fetch_document
      raise Invalid, "client metadata client_id doesn't match" unless doc["client_id"] == @client_id

      uris = Array(doc["redirect_uris"]).grep(String)
      raise Invalid, "client metadata has no redirect_uris" if uris.empty?

      client.update!(name: doc["client_name"].to_s.strip.presence&.truncate(80) || URI(@client_id).host,
                     redirect_uris: uris, fetched_at: Time.current)
    end

    def fetch_document
      uri = URI.parse(@client_id)
      address = public_address(uri.host)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.ipaddr = address
      http.open_timeout = http.read_timeout = TIMEOUT
      response = http.request(Net::HTTP::Get.new(uri, "Accept" => "application/json"))
      raise Invalid, "client metadata returned #{response.code}" unless response.is_a?(Net::HTTPOK)
      raise Invalid, "client metadata is too large" if response.body.to_s.bytesize > MAX_BYTES

      JSON.parse(response.body)
    rescue JSON::ParserError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, Net::HTTPBadResponse => e
      raise Invalid, "client metadata couldn't be fetched (#{e.class})"
    end

    def public_address(host)
      addresses = self.class.resolve(host)
      raise Invalid, "client host doesn't resolve" if addresses.empty?

      addresses.each do |a|
        ip = IPAddr.new(a)
        if ip.private? || ip.loopback? || ip.link_local? || ip.to_i.zero? || (ip.ipv6? && ip.ipv4_mapped?) ||
           (ip.ipv4? && CARRIER_NAT.include?(ip))
          raise Invalid, "client host isn't public"
        end
      end
      addresses.first
    end
  end
end
