# Stands in for Embeddings::Client: a deterministic 384-d vector per text (same text, same vector), and a record of
# every text it was asked to embed, so specs can check what was (and wasn't) re-embedded.
class FakeEmbeddings
  attr_reader :embedded_texts

  def initialize
    @embedded_texts = []
  end

  def embed(texts, kind: "passage")
    @embedded_texts.concat(texts)
    texts.map { |text| Random.new(Zlib.crc32(text)).then { |random| Array.new(384) { random.rand - 0.5 } } }
  end
end
