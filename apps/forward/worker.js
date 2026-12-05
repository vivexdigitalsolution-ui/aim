// partner.paw-j.com after the address switch: every address goes to the same page on aim.paw-j.com, with the Partner look.
// Temporary redirect (302) on purpose, so it can be undone. The browser keeps the part after # (password and invitation links).
export default {
  fetch(request) {
    const url = new URL(request.url)
    url.protocol = 'https:'
    url.hostname = 'aim.paw-j.com'
    url.port = ''
    if (!url.searchParams.has('v')) url.searchParams.set('v', 'partner')
    return Response.redirect(url.toString(), 302)
  },
}
