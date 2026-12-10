# Stands in for Embeddings::Client: a deterministic 384-d vector per text (same text, same vector), and a record of
# every text it was asked to embed, so specs can check what was (and wasn't) re-embedded. Pass vectors: to choose
# the vector for given texts (e.g. retrieval queries), so a spec controls the distances.
class FakeEmbeddings
  attr_reader :embedded_texts

  def initialize(vectors: {})
    @vectors = vectors
    @embedded_texts = []
  end

  def embed(texts, kind: "passage")
    @embedded_texts.concat(texts)
    texts.map { |text| @vectors.fetch(text) { random_vector(text) } }
  end

  private

  def random_vector(text)
    Random.new(Zlib.crc32(text)).then { |random| Array.new(384) { random.rand - 0.5 } }
  end
end
