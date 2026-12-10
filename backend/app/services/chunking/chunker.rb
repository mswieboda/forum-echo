module Chunking
  # Packs a topic's posts, in post_number order, into chunks whose posts total up to MAX_TOKENS (E3); the header
  # comes on top. A post is split only when it is over the limit on its own. Because packing follows post order,
  # a new reply usually changes only the last chunk.
  # Pure: builds unsaved Chunks (no embedding yet) and touches neither the database nor the network.
  class Chunker
    MAX_TOKENS = 400
    SEPARATOR = "\n\n".freeze

    Piece = Data.define(:post, :text)

    def call(topic, posts)
      pieces = posts.sort_by(&:post_number).flat_map { |post| pieces_of(post) }
      pack(pieces) { |group| join(group.map(&:text)) }.map { |group| build_chunk(topic, group) }
    end

    private

    # Every piece keeps the author label, so a split post is still attributed in each of its chunks.
    def pieces_of(post)
      label = "Post ##{post.post_number} by #{post.author}:\n"
      split(post.body_text, MAX_TOKENS - TokenEstimate.for(label)).map { |part| Piece.new(post, label + part) }
    end

    # By paragraph first; a paragraph that is too long on its own is cut by length.
    def split(text, limit)
      return [ text ] if TokenEstimate.for(text) <= limit

      paragraphs = text.split(/\n{2,}/).flat_map { |paragraph| paragraph.scan(/.{1,#{limit * TokenEstimate::CHARS_PER_TOKEN}}/m) }
      pack(paragraphs, limit) { |group| join(group) }.map { |group| join(group) }
    end

    # Greedily groups consecutive items while their joined text (given by the block) stays within the limit.
    def pack(items, limit = MAX_TOKENS)
      items.each_with_object([]) do |item, groups|
        if groups.any? && TokenEstimate.for(yield(groups.last + [ item ])) <= limit
          groups.last << item
        else
          groups << [ item ]
        end
      end
    end

    def join(texts)
      texts.join(SEPARATOR)
    end

    def build_chunk(topic, pieces)
      posts = pieces.map(&:post).uniq
      first_posted_at, last_posted_at = posts.map(&:posted_at).minmax
      chunk = Chunk.new(topic: topic, post_numbers: posts.map(&:post_number), body_text: join(pieces.map(&:text)),
                        header: header(topic, posts, first_posted_at, last_posted_at),
                        first_posted_at: first_posted_at, last_posted_at: last_posted_at)
      chunk.assign_attributes(token_estimate: TokenEstimate.for(chunk.text), content_hash: Digest::SHA256.hexdigest(chunk.text))
      chunk
    end

    def header(topic, posts, first_posted_at, last_posted_at)
      "[Topic: #{topic.title}] [Category: #{topic.category.presence || "none"}] " \
        "[Tags: #{topic.tags.presence&.join(", ") || "none"}] " \
        "[Posts ##{posts.first.post_number}–##{posts.last.post_number}] " \
        "[#{first_posted_at.to_date.iso8601}–#{last_posted_at.to_date.iso8601}]"
    end
  end
end
