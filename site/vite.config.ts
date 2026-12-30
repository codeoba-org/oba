import { defineConfig } from 'vite'
import oba from './.oba/client/vite.js'

export default defineConfig({ plugins: [oba()] })
