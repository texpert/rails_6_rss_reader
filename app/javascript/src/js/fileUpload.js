// Uploads the file of a file field directly to S3, with a presign from the Shrine endpoint.
// The hidden `.upload-data` field of the form then gives the uploaded file to Shrine.

const PRESIGN_PATH = '/s3/params'

// An upload stops after this time with no progress, and a presign request after this time with no answer,
// in seconds. The file field can give another time in `data-stall-seconds`.
const STALL_SECONDS = 30

// Asks the Shrine presign endpoint where and how to upload the file.
// A request with no answer gives no event, so the form would stay locked. The time limit stops such a request.
// The signal `leave` also stops the request: it tells that the user left the page.
async function presign(file, stallSeconds, leave) {
  const query = new URLSearchParams({ filename: file.name }),
    controller = new AbortController(),
    stallTimer = setTimeout(() => controller.abort(), stallSeconds * 1000)

  let failure = 'The presign request failed'

  leave.addEventListener('abort', () => controller.abort(), { once: true })

  try {
    const response = await fetch(`${PRESIGN_PATH}?${query}`,
      { headers: { Accept: 'application/json' }, signal: controller.signal })

    if (response.ok) return await response.json()

    failure += ` (${response.status})`
  } catch {
    // A request that fails on the network, and an answer that is not JSON, give an error with a text of the browser,
    // such as "Failed to fetch". The user gets the general text.
    if (controller.signal.aborted) failure = `The presign request stopped after ${stallSeconds} seconds with no answer`
  } finally {
    clearTimeout(stallTimer)
  }

  throw new Error(failure)
}

// Sends the file to the presigned URL in a POST request. XMLHttpRequest reports the progress of an upload, `fetch` does not.
// The signal `leave` stops the request, as in `presign`.
function send(file, { url, fields }, onProgress, stallSeconds, leave) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest(),
      body = new FormData()
    let stallTimer

    // A connection that stalls gives no event, so the form would stay locked.
    // Each progress event starts the time again.
    const watchForStall = () => {
      clearTimeout(stallTimer)
      stallTimer = setTimeout(() => xhr.abort(), stallSeconds * 1000)
    }

    Object.entries(fields).forEach(([name, value]) => body.append(name, value))
    body.append('file', file) // S3 ignores each field that follows the file

    xhr.open('POST', url)
    xhr.upload.addEventListener('progress', event => {
      watchForStall()
      if (event.lengthComputable) onProgress(Math.round(event.loaded / event.total * 100))
    })
    xhr.addEventListener('load', () => {
      if (xhr.status >= 200 && xhr.status < 300) resolve()
      else reject(new Error(`The upload failed (${xhr.status})`))
    })
    xhr.addEventListener('error', () => reject(new Error('The upload failed')))
    xhr.addEventListener('abort', () => {
      reject(new Error(`The upload stopped after ${stallSeconds} seconds with no progress`))
    })
    xhr.addEventListener('loadend', () => clearTimeout(stallTimer))
    leave.addEventListener('abort', () => xhr.abort(), { once: true })
    watchForStall()
    xhr.send(body)
  })
}

// Finds the element with this class in the parent, or adds it at the end of the parent.
function findOrAdd(parent, className, html) {
  if (!parent.querySelector(`.${className}`)) parent.insertAdjacentHTML('beforeend', html)

  return parent.querySelector(`.${className}`)
}

// A browser cannot show each image type, for example a TIFF image in Chrome. The preview then shows nothing,
// in place of the icon of a broken image. `decode` fails for such an image, and for an image with no source.
function showIfReadable(image) {
  image.decode().then(() => { image.hidden = false }, () => { image.hidden = true })
}

// `uploadChosenFile` tells that a file in the field is one that the user chose on this page, before this start.
function fileUpload(fileInput, { uploadChosenFile = false } = {}) {
  const form = fileInput.form,
    hiddenInput = form.querySelector('.upload-data'),
    imagePreview = document.querySelector('.upload-preview img'),
    formGroup = fileInput.parentNode,
    progress = findOrAdd(formGroup, 'upload-progress',
      '<div class="upload-progress progress mt-2" hidden><div class="progress-bar" role="progressbar"></div></div>'),
    progressBar = progress.querySelector('.progress-bar'),
    error = findOrAdd(formGroup, 'upload-error', '<div class="upload-error text-danger mt-2" role="alert" hidden></div>')

  // A field with no name is not sent with the form: only the hidden field gives the file to the server
  fileInput.removeAttribute('name')

  const showProgress = percent => {
    progressBar.style.width = `${percent}%`
    progressBar.setAttribute('aria-valuenow', percent)
  }

  // Do not let the user send the form while the upload runs
  const setBusy = busy => {
    fileInput.disabled = busy
    progress.hidden = !busy
    form.querySelectorAll('[type=submit]').forEach(button => { button.disabled = busy })
  }

  // Turbo keeps a copy of a page that the user leaves. After a page change during an upload, the copy has a locked form.
  setBusy(false)

  // The copy also keeps the chosen file. Without this line, the field shows a file that never reached S3.
  if (!uploadChosenFile) fileInput.value = ''

  // The image that the server gives
  if (imagePreview) showIfReadable(imagePreview)

  const upload = async () => {
    const file = fileInput.files[0]

    if (!file) return

    // Turbo keeps the document when the user leaves the page. The requests of the upload would then continue,
    // and no form would use the file. So the next page stops them.
    const leave = new AbortController(),
      stopRequests = () => leave.abort()

    error.hidden = true
    showProgress(0)
    setBusy(true)
    document.addEventListener('turbo:before-render', stopRequests)

    try {
      const stallSeconds = Number(fileInput.dataset.stallSeconds) || STALL_SECONDS,
        presigned = await presign(file, stallSeconds, leave.signal),
        type = file.type || presigned.fields['Content-Type'] // the browser does not know each file type

      if (!fileInput.accept.split(',').includes(type)) throw new Error(fileInput.dataset.typeError)

      await send(file, presigned, showProgress, stallSeconds, leave.signal)

      // The uploaded file data in the format that Shrine expects
      hiddenInput.value = JSON.stringify({
        id: presigned.fields.key.match(/^cache\/(.+)/)[1], // object key without prefix
        storage: 'cache',
        metadata: {
          size: file.size,
          filename: file.name,
          mime_type: type,
        }
      })

      if (imagePreview) {
        // The page no longer shows the preview of an earlier upload, so the browser can release that file
        if (imagePreview.src.startsWith('blob:')) URL.revokeObjectURL(imagePreview.src)

        imagePreview.src = URL.createObjectURL(file)
        showIfReadable(imagePreview)
      }
    } catch (exception) {
      if (leave.signal.aborted) return // the user left the page, so no error shows

      error.textContent = exception.message
      error.hidden = false
      fileInput.value = ''
    } finally {
      document.removeEventListener('turbo:before-render', stopRequests)
      setBusy(false)
    }
  }

  fileInput.addEventListener('change', upload)

  // The field gave its `change` event before this start, so no event starts the upload of that file
  if (uploadChosenFile) upload()
}

export default fileUpload
