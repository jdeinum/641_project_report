#let report(
  title: [],
  date: datetime.today(),
  name: "Jacob Deinum",
  professor: none,
  body,
) = {
  set document(title: [CMPUT 641 Project Report], author: name)
  set page(
    paper: "us-letter",
    margin: 1in,
    numbering: "1",
    number-align: center,
  )
  // the lit reviews' text and heading specification
  set text(font: ("Times New Roman", "New Computer Modern"), size: 12pt)
  set par(justify: true, leading: 0.7em, spacing: 1.1em)
  set heading(numbering: "1.1")
  show heading: it => if it.numbering == none { it } else {
    block[#counter(heading).display(it.numbering)#h(1em)#it.body]
  }
  show heading.where(level: 1): set text(size: 14pt)
  show heading.where(level: 2): set text(size: 12pt)
  show heading: set block(above: 1.6em, below: 0.9em)
  set list(indent: 1em, marker: ([–], [•]))
  set enum(indent: 1em)
  // justified text stretches the gaps in narrow table cells
  show table: set par(justify: false)

  let row(label, value) = par(hanging-indent: 2em, justify: true)[*#label:*
    #value]

  block(width: 100%, stroke: 0.8pt, inset: 8pt)[
    #set par(spacing: 0.9em)
    #text(size: 1.15em, weight: "bold")[CMPUT 641 Project Report]
    #row("Title")[#title]
    #row("Date")[#date.display("[month repr:long] [day], [year]")]
    #row("Name")[#name]
    #if professor != none { row("Professor", professor) }
  ]

  body
}

// Appendices after the references, numbered A, B, ...
#let appendix(body) = {
  set heading(numbering: "A.1", supplement: [Appendix])
  counter(heading).update(0)
  body
}
