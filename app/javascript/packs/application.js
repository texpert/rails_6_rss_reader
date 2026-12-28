/* eslint no-console:0 */
// This file is automatically compiled by Webpack, along with any other files
// present in this directory. You're encouraged to place your actual application logic in
// a relevant structure within app/packs and only use these pack files to reference
// that code so it'll be compiled.
//
// To reference this file, add <%= javascript_pack_tag 'application' %> to the appropriate
// layout file, like app/views/layouts/application.html.erb

// Uncomment to copy all static images under ../images to the output folder and reference
// them with the image_pack_tag helper in views (e.g <%= image_pack_tag 'rails.png' %>)
// or the `imagePath` JavaScript helper below.
//
// const images = require.context('../images', true)
// const imagePath = (name) => images(name, true)

import 'core-js/stable';
import "@hotwired/turbo-rails";

import '../src/js/bootstrap_custom.js'
import '../src/js/pagy.js.erb'
import fileUpload from '../src/js/fileUpload.js'

// Turbo sends `turbo:load` after a page visit. After a form response with errors, it sends only `turbo:render`.
// A page visit can send both events for the same field, so the script keeps the fields that it started.
const startedFields = new WeakSet()

// This script starts after the browser shows the page, so the user can choose a file before the first start.
// Only the first start can find such a file. At a later start, a file in the field comes from a copy of the page
// that Turbo kept.
let firstStart = true

const startUploads = () => {
  const uploadChosenFile = firstStart

  firstStart = false
  document.querySelectorAll('.upload-file').forEach(fileInput => {
    if (startedFields.has(fileInput)) return

    startedFields.add(fileInput)
    fileUpload(fileInput, { uploadChosenFile })
  })
}

document.addEventListener('turbo:load', startUploads)
document.addEventListener('turbo:render', startUploads)
