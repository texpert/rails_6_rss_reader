# frozen_string_literal: true

class Uploader < Shrine
  # The record is saved, but the processing of its file did not start. The record no longer has the file.
  class PromoteError < StandardError
    attr_reader :record

    def initialize(record, message)
      @record = record
      super(message)
    end
  end

  class Attacher
    # Shrine calls this method after the commit of the record. It deletes the earlier file, and then starts
    # the processing of the new file. In development, Que runs both jobs at once, so their errors arrive here.
    def finalize
      super
    rescue StandardError => e
      raise unless cached? # the record has no new file to process

      log_error(e, 'is not processed')
      remove_unprocessed_file
      raise PromoteError.new(record, e.message)
    end

    private

    # Shrine calls this method after the commit of a destroyed record. The record is gone, so an error of
    # the delete job does not fail the request. The log has the error, and the file stays in its storage.
    def activerecord_after_destroy
      super
    rescue StandardError => e
      log_error(e, 'is not deleted')
    end

    # The page of the user shows a general message or no message, so the log has the detail of the error.
    def log_error(error, problem)
      Shrine.logger.error do
        ["The #{name} of #{record.class} #{record.id} #{problem}: #{error.class}: #{error.message}",
         *Rails.backtrace_cleaner.clean(error.backtrace)].join("\n")
      end
    end

    # No job will process the cached file, and Shrine starts no processing for a file that did not change.
    # The record would thus keep a logo that has no versions. So the record loses the file, and the user
    # chooses it again.
    def remove_unprocessed_file
      unprocessed_file = file
      @previous = nil # the record has no change of the file to complete
      set(nil)
      persist
      delete_from_cache(unprocessed_file)
    end

    # Shrine deletes no cached file. A failed deletion must not hide the error of the processing.
    def delete_from_cache(cached_file)
      cached_file.delete
    rescue StandardError => e
      Shrine.logger.error { "The cached file #{cached_file.id} is not deleted: #{e.message}" }
    end
  end

  def generate_location(_io, metadata: {}, **context)
    if (@record = context[:record])
      id = @record.id
      type = owner_type_and_id == "#{resource_class}/#{id}" ? resource_class : "#{owner_type_and_id}/#{resource_class}"
    end
    name = context[:name]

    dirname, slash, basename = super.rpartition('/')
    basename = "#{context[:version]}-#{basename}" if context[:version]
    original = dirname + slash + basename

    [type, id, name, original].compact.join('/')
  end

  private

  def resource_class
    return @resource_class if defined?(@resource_class)

    parts = @record.class.name.downcase.split('::')
    @resource_class = (separator = opts[:pretty_location_namespace]) ? parts.join(separator) : parts.last
  end

  def owner_type_and_id
    return @owner_type_and_id if defined?(@owner_type_and_id)

    if @record.respond_to?(:owner)
      record_owner_type = @record.owner_type.downcase
      record_owner_id = @record.owner_id
    else
      record_owner_type = resource_class
      record_owner_id = @record.id
    end

    @owner_type_and_id = "#{record_owner_type}/#{record_owner_id}"
  end
end
