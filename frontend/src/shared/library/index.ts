/** The firm's fixed library: blank document templates and the standard registration checklists. Not client data. */
import checklists from './defaultChecklists.generated.json'
import { GENERATED_TEMPLATES } from './docTemplates.generated'

export interface DocTemplate { id: string; name: string; category: string; description: string; file?: string; kind?: 'pdf' | 'xlsx' }
export interface ChecklistPack { id: string; category: string; filing: string; items: { name: string; [k: string]: unknown }[] }

export const DOC_TEMPLATES: DocTemplate[] = GENERATED_TEMPLATES.map(t => ({ ...t }))
export const STANDARD_CHECKLISTS = checklists as ChecklistPack[]
