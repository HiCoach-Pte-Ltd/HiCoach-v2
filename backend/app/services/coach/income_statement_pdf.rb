module Coach
  # The income statement as an A4 PDF, a page for each statement given, written by hand: one table of text needs no library.
  # It uses Helvetica, which every PDF reader has, so nothing is embedded; the words of a name in letters it
  # doesn't have (Chinese, Tamil) are left out rather than shown wrong, and the coach's page address says whose it is.
  class IncomeStatementPdf
    LEFT = 56
    RIGHT = 539
    TOP = 780
    ROW = 22
    # A name fits the page's width in this many letters, capitals too.
    NAME_LINE = 60
    # The right edges of the three amounts.
    COLUMNS = [ 330, 435, RIGHT ].freeze
    HEADINGS = [ "Students paid", "HiCoach's fee", "You received" ].freeze
    GREY = "0.365 0.42 0.396".freeze
    INK = "0.043 0.075 0.067".freeze
    GREEN = "0.008 0.388 0.263".freeze
    LINE = "0.8 0.85 0.825".freeze
    # Helvetica's letter widths, in thousandths of the size, for what is lined up on the right:
    # [regular, bold].
    WIDTHS = { " " => [ 278, 278 ], "," => [ 278, 278 ], "." => [ 278, 278 ], "-" => [ 333, 333 ], "'" => [ 191, 238 ], "C" => [ 722, 722 ],
               "H" => [ 722, 722 ], "S" => [ 667, 667 ], "Y" => [ 667, 667 ], "a" => [ 556, 556 ], "c" => [ 500, 556 ], "d" => [ 556, 611 ],
               "e" => [ 556, 556 ], "f" => [ 278, 333 ], "h" => [ 556, 611 ], "i" => [ 222, 278 ], "n" => [ 556, 611 ], "o" => [ 556, 611 ],
               "p" => [ 556, 611 ], "r" => [ 333, 389 ], "s" => [ 500, 556 ], "t" => [ 278, 333 ], "u" => [ 556, 611 ], "v" => [ 500, 556 ] }.freeze
    DIGIT = 556

    def initialize(*statements)
      @statements = statements
    end

    def render
      # Objects 1 to 4 are the same for every page; then each page and what is on it. The last is the title.
      pages = @statements.each_with_index.flat_map do |statement, i|
        [ "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents #{6 + 2 * i} 0 R /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> >>",
          stream(drawn(statement)) ]
      end
      kids = @statements.each_index.map { "#{5 + 2 * _1} 0 R" }.join(" ")
      file([ "<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [#{kids}] /Count #{@statements.size} >>", font("Helvetica"), font("Helvetica-Bold"),
             *pages, "<< /Title (Income statement #{@statements.map(&:year).minmax.uniq.join(' to ')}) /Producer (HiCoach) >>" ])
    end

    private

    def drawn(statement)
      @statement, @marks = statement, []
      draw
      @marks.join("\n")
    end

    def draw
      text(LEFT, TOP, "Income statement #{@statement.year}", size: 20, bold: true)
      text_right(RIGHT, TOP, "HiCoach", size: 13, bold: true, color: GREEN)
      dates = [ @statement.from, @statement.to ].map { _1.strftime("%-d %B %Y") }.join(" to ")
      y = TOP - 8
      ActionController::Base.helpers.word_wrap(name, line_width: NAME_LINE).lines(chomp: true).each { text(LEFT, y -= 16, _1) }
      text(LEFT, y -= 16, @statement.coach_page) if letters_left_out?
      text(LEFT, y -= 16, "#{dates}. All amounts in Singapore dollars.", color: GREY)

      y -= 40
      row(y, "Month", HEADINGS, bold: true)
      @statement.months.each do |month|
        line(y - 7, 0.5, LINE)
        y -= ROW
        row(y, month.label, [ month.paid, month.fee, month.received ].map { amount(_1) })
      end
      line(y - 7, 1.5)
      y -= ROW
      row(y, "Total", [ @statement.paid, @statement.fee, @statement.received ].map { amount(_1) }, bold: true)
      @statement.notes.each_with_index { |note, i| text(LEFT, y - 32 - i * 16, note, color: GREY) }
    end

    def row(y, label, values, bold: false)
      text(LEFT, y, label, bold: bold)
      values.zip(COLUMNS).each { |value, right| text_right(right, y, value, bold: bold) }
    end

    def line(y, width, color = INK) = @marks << "#{color} RG #{width} w #{LEFT} #{y} m #{RIGHT} #{y} l S"

    def text_right(right, y, words, size: 11, bold: false, color: INK)
      width = words.each_char.sum { |c| c.match?(/\d/) ? DIGIT : WIDTHS.fetch(c)[bold ? 1 : 0] } * size / 1000.0
      text((right - width).round(2), y, words, size: size, bold: bold, color: color)
    end

    def text(x, y, words, size: 11, bold: false, color: INK)
      escaped = words.encode("Windows-1252").b.gsub(/[\\()]/n) { "\\#{_1}" }
      @marks << "BT #{color} rg /F#{bold ? 2 : 1} #{size} Tf #{x} #{y} Td (".b + escaped + ") Tj ET".b
    end

    # "李明 Li Ming" is Li Ming, and "Nguyễn An" Nguyen An.
    def name
      latin = @statement.coach_name.split.grep(/\p{Latin}/).join(" ")
      latin.encode("Windows-1252") && latin
    rescue EncodingError
      ActiveSupport::Inflector.transliterate(latin.unicode_normalize(:nfd).gsub(/\p{Mn}/, ""), "")
    end

    def letters_left_out? = @statement.coach_name.match?(/[\p{L}&&[^\p{Latin}]]/)

    def amount(cents)
      dollars, rest = cents.abs.divmod(100)
      "#{'-' if cents.negative?}#{dollars.to_fs(:delimited)}.#{format('%02d', rest)}"
    end

    def font(name) = "<< /Type /Font /Subtype /Type1 /BaseFont /#{name} /Encoding /WinAnsiEncoding >>"
    def stream(body) = "<< /Length #{body.bytesize} >>\nstream\n".b + body + "\nendstream".b

    # The numbered objects, then where each one starts.
    def file(objects)
      out = "%PDF-1.4\n".b
      starts = objects.each_with_index.map do |object, i|
        out.bytesize.tap { out << "#{i + 1} 0 obj\n".b << object.b << "\nendobj\n".b }
      end
      table = out.bytesize
      out << "xref\n0 #{objects.size + 1}\n0000000000 65535 f \n".b
      starts.each { out << format("%010d 00000 n \n", _1).b }
      out << "trailer\n<< /Size #{objects.size + 1} /Root 1 0 R /Info #{objects.size} 0 R >>\nstartxref\n#{table}\n%%EOF\n".b
    end
  end
end
