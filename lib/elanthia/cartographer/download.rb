# frozen_string_literal: true

require "fileutils"
require "net/http"
require "uri"

module Elanthia
  module Cartographer
    # Fetches a published map database.
    module Download
      MAX_REDIRECTS = 5

      # Raised when the download fails or doesn't hold a map.
      class Failed < Error; end

      # Download a map and write it to path, but only once it has been checked
      # to be a map: an error page never replaces a good file.
      # @param url [String]
      # @param path [String]
      # @return [Hash{Symbol => Integer}] :bytes and :rooms
      # @raise [Failed]
      def self.fetch(url, path)
        body = get(URI(url))
        rooms = Mapdb.parse(body)
        FileUtils.mkdir_p(File.dirname(path))
        tmp = "#{path}.#{Process.pid}.tmp"
        File.binwrite(tmp, body)
        File.rename(tmp, path)
        { bytes: body.bytesize, rooms: rooms.size }
      rescue Mapdb::FormatError => e
        raise Failed, "#{url} is not a map database: #{e.message}"
      ensure
        File.delete(tmp) if tmp && File.exist?(tmp)
      end

      def self.get(uri, redirects = MAX_REDIRECTS)
        response = Net::HTTP.get_response(uri)
        case response
        when Net::HTTPSuccess
          response.body.force_encoding(Encoding::UTF_8)
        when Net::HTTPRedirection
          raise Failed, "too many redirects from #{uri}" if redirects.zero?

          get(URI.join(uri.to_s, response["location"]), redirects - 1)
        else
          raise Failed, "#{uri} returned #{response.code} #{response.message}"
        end
      rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError => e
        raise Failed, "could not fetch #{uri}: #{e.message}"
      end
      private_class_method :get
    end
  end
end
