module Oba
  # Files on disk, S3 or Cloudflare R2, chosen by STORAGE_URL:
  #   file://data/files
  #   s3://KEY:SECRET@s3.eu-central-1.amazonaws.com/bucket?region=eu-central-1
  #   s3://KEY:SECRET@ACCOUNT.r2.cloudflarestorage.com/bucket?region=auto
  module Storage
    KEY = %r{\A[\w.\-]+(/[\w.\-]+)*\z}
    # Shown in the browser. Everything else is downloaded, because HTML or SVG could run scripts on this site.
    SHOWN = %w[image/png image/jpeg image/gif image/webp image/avif application/pdf video/mp4 audio/mpeg].freeze

    class << self
      def open(url)
        case url
        when %r{\Afile://} then Disk.new(File.expand_path(url.delete_prefix("file://"), Oba.root))
        when %r{\As3://} then S3.new(url)
        else raise SetupError.new("STORAGE_URL is not valid", hint: "Use file://data/files or s3://KEY:SECRET@host/bucket?region=auto")
        end
      end

      def check_key!(key)
        ok = key.is_a?(String) && key.match?(KEY) && !key.split("/").intersect?([".", ".."])
        raise ArgumentError, "#{key.inspect} is not a file key. Use letters, numbers, dots, dashes and slashes." unless ok
        key
      end

      # Serves signed links to files on disk.
      def answer(request)
        key = request.path_info[%r{\A/_files/(.+)\z}, 1] or return nil
        ends = request.query_input["ends"].to_s
        valid = Oba.storage.is_a?(Disk) && Oba.signed?("#{key}:#{ends}", request.query_input["signature"], purpose: "file") && ends.to_i > Time.now.to_i
        file = valid && Oba.storage.path(key)
        raise HTTPError.new(404) unless file && File.file?(file)
        type = Marcel::MimeType.for(Pathname.new(file))
        headers = { "content-type" => type, "cache-control" => "private, max-age=300" }
        headers["content-disposition"] = "attachment" unless SHOWN.include?(type)
        status, more, body = Rack::Files.new(nil).serving(request, file)
        [status, more.merge(headers), body]
      end
    end

    class Disk
      def initialize(folder) = @folder = folder

      def put(key, content, type: nil)
        file = path(key)
        FileUtils.mkdir_p(File.dirname(file))
        temporary = "#{file}.#{SecureRandom.hex(4)}.part"
        File.open(temporary, "wb") { |f| IO.copy_stream(Storage.source(content), f) }
        File.rename(temporary, file) # a reader never sees half a file
        key
      end

      def get(key) = File.exist?(path(key)) ? File.binread(path(key)) : nil
      def download(key, to) = FileUtils.cp(path(key), to)
      def delete(key) = FileUtils.rm_f(path(key))
      def exists?(key) = File.exist?(path(key))
      def list(prefix = "") = Dir[File.join(@folder, "#{prefix}**/*")].select { File.file?(it) }.map { it.delete_prefix("#{@folder}/") }.sort
      def path(key) = File.join(@folder, Storage.check_key!(key))

      # A link that works for a limited time.
      def url(key, expires_in: 300)
        Storage.check_key!(key)
        ends = Time.now.to_i + expires_in
        Oba.url("/_files/#{key}?ends=#{ends}&signature=#{Oba.sign("#{key}:#{ends}", purpose: "file")}")
      end
    end

    class S3
      def initialize(url)
        require "aws-sdk-s3"
        address = URI(url)
        options = URI.decode_www_form(address.query.to_s).to_h
        @bucket = address.path.delete_prefix("/")
        port = address.port && ![443, 80].include?(address.port) ? ":#{address.port}" : ""
        scheme = options["insecure"] == "true" ? "http" : "https"
        @client = Aws::S3::Client.new(
          access_key_id: URI.decode_www_form_component(address.user.to_s), secret_access_key: URI.decode_www_form_component(address.password.to_s),
          endpoint: "#{scheme}://#{address.host}#{port}", region: options.fetch("region", "auto"), force_path_style: true,
          # R2 and other servers don't know the newer checksum headers.
          request_checksum_calculation: "when_required", response_checksum_validation: "when_required")
      rescue LoadError
        raise SetupError.new("S3 storage needs one more gem", hint: "Run: bundle add aws-sdk-s3")
      end

      def put(key, content, type: nil)
        source = Storage.source(content)
        type ||= Marcel::MimeType.for(source.tap(&:rewind))
        source.rewind
        shown = SHOWN.include?(type)
        @client.put_object(bucket: @bucket, key: Storage.check_key!(key), body: source, content_type: type, content_disposition: shown ? "inline" : "attachment")
        key
      end

      def get(key)
        @client.get_object(bucket: @bucket, key: Storage.check_key!(key)).body.read
      rescue Aws::S3::Errors::NoSuchKey
        nil
      end

      def download(key, to) = @client.get_object(bucket: @bucket, key: Storage.check_key!(key), response_target: to)
      def delete(key) = @client.delete_object(bucket: @bucket, key: Storage.check_key!(key))

      def exists?(key)
        @client.head_object(bucket: @bucket, key: Storage.check_key!(key))
        true
      rescue Aws::S3::Errors::NotFound
        false
      end

      def list(prefix = "") = @client.list_objects_v2(bucket: @bucket, prefix:).flat_map { |page| page.contents.map(&:key) }.sort

      def url(key, expires_in: 300)
        Aws::S3::Presigner.new(client: @client).presigned_url(:get_object, bucket: @bucket, key: Storage.check_key!(key), expires_in:)
      end
    end

    def self.source(content)
      case content
      when Upload then File.open(content.path, "rb")
      when Pathname then content.open("rb")
      when String then StringIO.new(content)
      else content.tap { it.rewind if it.respond_to?(:rewind) }
      end
    end
  end
end
