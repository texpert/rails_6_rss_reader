// Uploads the file of a file field directly to S3, with a presign from the Shrine endpoint.
// The hidden `.upload-data` field of the form then gives the uploaded file to Shrine.

const PRESIGN_PATH = '/s3/params'

// Asks the Shrine presign endpoint where and how to upload the file.
async function presign(file) {
  const query = new URLSearchParams({ filename: file.name, type: file.type })
  const response = await fetch(`${PRESIGN_PATH}?${query}`, { headers: { Accept: 'application/json' } })

  if (!response.ok) throw new Error(`The presign request failed (${response.status})`)

  return response.json()
}

// Sends the file to the presigned URL. XMLHttpRequest reports the progress of an upload, `fetch` does not.
function send(file, { method, url, fields, headers }, onProgress) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest()
    let body = file

    if (method.toUpperCase() === 'POST') {
      body = new FormData()
      Object.entries(fields).forEach(([name, value]) => body.append(name, value))
      body.append('file', file) // S3 ignores each field that follows the file
    }

    xhr.open(method, url)
    Object.entries(headers).forEach(([name, value]) => xhr.setRequestHeader(name, value))
    xhr.upload.addEventListener('progress', event => {
      if (event.lengthComputable) onProgress(Math.round(event.loaded / event.total * 100))
    })
    xhr.addEventListener('load', () => {
      if (xhr.status >= 200 && xhr.status < 300) resolve()
      else reject(new Error(`The upload failed (${xhr.status})`))
    })
    xhr.addEventListener('error', () => reject(new Error('The upload failed')))
    xhr.send(body)
  })
}

// The object key of the upload: a field of a POST presign, the path of a PUT presign.
function objectKey({ url, fields }) {
  return fields.key || decodeURIComponent(new URL(url).pathname.slice(1))
}

// Finds the element with this class in the parent, or adds it at the end of the parent.
function findOrAdd(parent, className, html) {
  if (!parent.querySelector(`.${className}`)) parent.insertAdjacentHTML('beforeend', html)

  return parent.querySelector(`.${className}`)
}

function fileUpload(fileInput) {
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

  fileInput.addEventListener('change', async () => {
    const file = fileInput.files[0]

    if (!file) return

    error.hidden = true
    showProgress(0)
    setBusy(true)

    try {
      const presigned = await presign(file)

      await send(file, presigned, showProgress)

      // The uploaded file data in the format that Shrine expects
      hiddenInput.value = JSON.stringify({
        id: objectKey(presigned).match(/^cache\/(.+)/)[1], // object key without prefix
        storage: 'cache',
        metadata: {
          size: file.size,
          filename: file.name,
          mime_type: file.type || presigned.fields['Content-Type'], // the browser does not know each file type
        }
      })

      if (imagePreview && file.type.startsWith('image/')) imagePreview.src = URL.createObjectURL(file)
    } catch (exception) {
      error.textContent = exception.message
      error.hidden = false
      fileInput.value = ''
    } finally {
      setBusy(false)
    }
  })
}

export default fileUpload
