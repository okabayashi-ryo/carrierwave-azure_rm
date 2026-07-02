require 'rspec'
require 'carrierwave'
require 'carrierwave-azure_rm'
require 'securerandom'
require 'tempfile'

describe CarrierWave::Storage::AzureRM::File do
  let(:container_name) { 'test-container' }
  let(:uploader) { double('uploader', azure_container: container_name) }
  let(:stored_blobs) { {} }
  let(:pending_blocks) { Hash.new { |hash, key| hash[key] = {} } }
  let(:connection) do
    connection = double('connection')
    allow(connection).to receive(:list_containers).and_return([double(name: container_name)])
    allow(connection).to receive(:put_blob_block) do |_container, path, block_id, content|
      pending_blocks[path][block_id] = content.dup
    end
    allow(connection).to receive(:commit_blob_blocks) do |_container, path, blocks, _options|
      stored_blobs[path] = blocks.map { |(block_id)| pending_blocks[path].fetch(block_id) }.join
    end
    allow(connection).to receive(:get_blob) do |_container, path|
      [double('blob'), stored_blobs.fetch(path)]
    end
    connection
  end

  def build_file(bytes)
    tempfile = Tempfile.new('azure_rm_spec')
    tempfile.binmode
    tempfile.write(bytes)
    tempfile.flush
    double('sanitized_file', file: tempfile.path, content_type: 'application/octet-stream')
  end

  describe '#store! with a file larger than the 4MB chunk size' do
    let(:original) { SecureRandom.random_bytes(5 * 1024 * 1024) }
    let(:azure_file) { described_class.new(uploader, connection, 'uploads/large.bin') }

    before do
      azure_file.store!(build_file(original))
    end

    it 'commits all blocks in order' do
      expect(stored_blobs['uploads/large.bin']).to eq original
    end

    it 'reads back the full content on the same instance' do
      expect(azure_file.read.bytesize).to eq original.bytesize
      expect(azure_file.read).to eq original
    end
  end
end
