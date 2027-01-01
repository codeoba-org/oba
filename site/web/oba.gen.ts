// Written by oba from the `show` lines and `input` blocks. Don't edit it. Commit it.

export interface Pages {
  "/": {
    tents: Array<{
      url: string
      file: string
      code: string
    }>
    hello: Array<{
      file: string
      code: string
    }>
    box: Array<{
      want: string
      code: string
      doc: string
    }>
    source: string
  }
  "docs": {
    q: string
    groups: Array<{
      title: string
      docs: Array<{
        slug: string
        title: string
      }>
    }>
    results: Array<{
      title: string
      page: string
      url: string
      text: string
    }>
  }
  "docs/_page": {
    title: string
    description: string
    html: string
    slug: string
    sections: Array<{
      id: string
      title: string
    }>
    groups: Array<{
      title: string
      docs: Array<{
        slug: string
        title: string
      }>
    }>
  }
}

export interface Inputs {

}

export type SharedProps = {
  stars: number | null
}

export type PageProps<Name extends keyof Pages> = Pages[Name]
export type ActionInput<Name extends keyof Inputs> = Inputs[Name]
