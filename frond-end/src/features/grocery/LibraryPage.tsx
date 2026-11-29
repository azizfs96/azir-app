import { useEffect, useMemo, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { useInfiniteQuery, useMutation, useQuery, useQueryClient, type InfiniteData } from '@tanstack/react-query'
import { Check, CheckSquare, Library, Plus, Search, Square, X } from 'lucide-react'
import { api, errorMessage, type ApiError } from '@/api/client'
import type { CatalogCategoryRow, CatalogProduct, MenuCategory, MenuItem } from '@/api/types'
import { useT } from '@/app/i18n'
import { Button } from '@/components/ui/Button'
import { Input } from '@/components/ui/Input'
import { Modal } from '@/components/shared/Modal'
import { PageHeader } from '@/components/shared/PageHeader'
import { cn } from '@/lib/cn'

/**
 * The shared product library: thousands of ready-made grocery products with
 * photos. The merchant searches or browses by category, ticks what the shop
 * stocks, types prices and the products land in the store's own catalogue.
 *
 * Built for size: the server pages the list (36 at a time) and the grid
 * streams more as you scroll; photos load lazily; a search only fires after
 * typing pauses. Nothing here touches the restaurant or beauty templates.
 */
type LibraryPage_ = { data: CatalogProduct[]; meta: { current_page: number; per_page: number; has_more: boolean } }
type AddRow = { catalog_product_id: number; price: number; compare_at_price?: number | null; stock_quantity?: number | null; is_featured?: boolean; menu_category_id?: number | null }
type AddResult = { data: MenuItem[]; skipped: { catalog_product_id: number; menu_item_id: number }[] }

const PER_PAGE = 36
const LIBRARY_KEY = 'catalog-library'

function useDebounced<T>(value: T, ms: number): T {
  const [v, setV] = useState(value)
  useEffect(() => {
    const id = setTimeout(() => setV(value), ms)
    return () => clearTimeout(id)
  }, [value, ms])
  return v
}

export function LibraryPage() {
  const t = useT()
  const L = t.grocery.library
  const queryClient = useQueryClient()

  const [search, setSearch] = useState('')
  const q = useDebounced(search.trim(), 300)
  const [category, setCategory] = useState<number | null>(null)
  const [selected, setSelected] = useState<Map<number, CatalogProduct>>(new Map())
  const [adding, setAdding] = useState<CatalogProduct[] | null>(null)
  const [notice, setNotice] = useState<string | null>(null)

  const { data: categories } = useQuery({
    queryKey: [LIBRARY_KEY, 'categories'],
    queryFn: async () => (await api.get<{ data: CatalogCategoryRow[]; total: number }>('/merchant/catalog/library/categories')).data,
    staleTime: 10 * 60_000,
  })

  const products = useInfiniteQuery({
    queryKey: [LIBRARY_KEY, 'list', q, category],
    queryFn: async ({ pageParam }) => (await api.get<LibraryPage_>('/merchant/catalog/library', {
      params: { q: q || undefined, category_id: category ?? undefined, page: pageParam, per_page: PER_PAGE },
    })).data,
    initialPageParam: 1,
    getNextPageParam: (last) => (last.meta.has_more ? last.meta.current_page + 1 : undefined),
    staleTime: 60_000,
  })
  const rows = useMemo(() => products.data?.pages.flatMap((p) => p.data) ?? [], [products.data])

  // Load the next page when the sentinel at the bottom scrolls into view.
  const sentinel = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const el = sentinel.current
    if (!el || !products.hasNextPage) return
    const io = new IntersectionObserver((entries) => {
      if (entries[0]?.isIntersecting && !products.isFetchingNextPage) void products.fetchNextPage()
    }, { rootMargin: '600px' })
    io.observe(el)
    return () => io.disconnect()
  }, [products.hasNextPage, products.isFetchingNextPage, products.fetchNextPage, rows.length, products])

  const toggleSelect = (p: CatalogProduct) => setSelected((prev) => {
    const next = new Map(prev)
    if (next.has(p.id)) next.delete(p.id)
    else next.set(p.id, p)
    return next
  })

  // After an add, flag the copies in every cached page instead of refetching
  // everything the merchant has scrolled through.
  const markAdded = (result: AddResult) => {
    const byProduct = new Map<number, number>()
    for (const item of result.data) if (item.catalog_product_id != null) byProduct.set(item.catalog_product_id, item.id)
    for (const s of result.skipped) byProduct.set(s.catalog_product_id, s.menu_item_id)
    queryClient.setQueriesData<InfiniteData<LibraryPage_>>({ queryKey: [LIBRARY_KEY, 'list'] }, (old) => old && ({
      ...old,
      pages: old.pages.map((pg) => ({
        ...pg,
        data: pg.data.map((p) => (byProduct.has(p.id) ? { ...p, menu_item_id: byProduct.get(p.id)! } : p)),
      })),
    }))
    setSelected((prev) => {
      const next = new Map(prev)
      for (const id of byProduct.keys()) next.delete(id)
      return next
    })
    void queryClient.invalidateQueries({ queryKey: ['menu-items'] })
    void queryClient.invalidateQueries({ queryKey: ['menu-categories'] })
    void queryClient.invalidateQueries({ queryKey: ['grocery-dashboard'] })
    setNotice(result.skipped.length ? L.addedWithSkipped(result.data.length, result.skipped.length) : L.added(result.data.length))
  }

  const total = categories?.total
  const selectedList = useMemo(() => [...selected.values()], [selected])

  return (
    <>
      <PageHeader
        title={L.title}
        subtitle={total != null ? L.subtitle(total) : L.subtitleLoading}
        action={<Link to="/catalog"><Button variant="secondary">{L.backToCatalog}</Button></Link>}
      />

      {notice && (
        <div className="mb-4 flex items-center justify-between gap-3 rounded-lg border border-ok-600/25 bg-ok-50 px-4 py-2.5 text-sm text-ok-600">
          <span>{notice}</span>
          <div className="flex items-center gap-3">
            <Link to="/catalog" className="font-medium underline">{L.viewInCatalog}</Link>
            <button onClick={() => setNotice(null)} aria-label={t.common.close}><X className="size-4" /></button>
          </div>
        </div>
      )}

      <div className="relative mb-3">
        <Search className="pointer-events-none absolute start-3 top-1/2 size-4 -translate-y-1/2 text-ink-400" />
        <input
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          placeholder={L.search}
          className="h-11 w-full rounded-lg border border-ink-200 bg-white ps-9 pe-3 text-sm outline-none focus:border-fresh-600"
        />
      </div>

      <div className="mb-4 flex gap-2 overflow-x-auto pb-2">
        <Chip label={L.all} active={category === null} onClick={() => setCategory(null)} />
        {(categories?.data ?? []).map((c) => (
          <Chip key={c.id} label={c.name_ar} count={c.count} active={category === c.id} onClick={() => setCategory(category === c.id ? null : c.id)} />
        ))}
      </div>

      {products.isLoading ? (
        <p className="text-sm text-ink-500">{t.common.loading}</p>
      ) : products.isError ? (
        <div className="py-10 text-center text-sm text-bad-600">
          {errorMessage(products.error, t.common.error)}
          <Button size="sm" variant="secondary" className="ms-3" onClick={() => void products.refetch()}>{t.common.retry}</Button>
        </div>
      ) : rows.length === 0 ? (
        <div className="rounded-2xl border border-dashed border-ink-200 py-16 text-center">
          <Library className="mx-auto mb-3 size-8 text-ink-300" />
          <p className="text-sm font-medium text-ink-900">{total === 0 ? L.emptyLibrary : L.noResults}</p>
          {total === 0 && <p className="mt-1 text-xs text-ink-500">{L.emptyLibraryHint}</p>}
        </div>
      ) : (
        <>
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-5">
            {rows.map((p) => (
              <LibraryCard
                key={p.id}
                product={p}
                selected={selected.has(p.id)}
                onSelect={() => toggleSelect(p)}
                onAdd={() => setAdding([p])}
              />
            ))}
          </div>
          <div ref={sentinel} className="flex justify-center py-6">
            {products.isFetchingNextPage
              ? <span className="text-sm text-ink-500">{t.common.loading}</span>
              : products.hasNextPage
                ? <Button variant="secondary" onClick={() => void products.fetchNextPage()}>{L.loadMore}</Button>
                : <span className="text-xs text-ink-400">{L.endOfList(rows.length)}</span>}
          </div>
        </>
      )}

      {selectedList.length > 0 && (
        <div className="fixed inset-x-0 bottom-4 z-40 flex justify-center px-4">
          <div className="flex items-center gap-3 rounded-full border border-ink-200 bg-white px-4 py-2 shadow-lg">
            <span className="text-sm font-medium text-ink-900">{L.selectedCount(selectedList.length)}</span>
            <Button size="sm" variant="ghost" onClick={() => setSelected(new Map())}>{L.clearSelection}</Button>
            <Button size="sm" className="bg-fresh-700 hover:bg-fresh-800" onClick={() => setAdding(selectedList)}>
              <Plus className="size-4" /> {L.addSelected}
            </Button>
          </div>
        </div>
      )}

      {adding && (
        <AddModal
          products={adding}
          onClose={() => setAdding(null)}
          onAdded={(res) => { setAdding(null); markAdded(res) }}
        />
      )}
    </>
  )
}

function Chip({ label, count, active, onClick }: { label: string; count?: number; active: boolean; onClick: () => void }) {
  return (
    <button
      onClick={onClick}
      className={cn(
        'flex shrink-0 items-center gap-1.5 rounded-full border px-3 py-1.5 text-[13px] transition-colors',
        active ? 'border-fresh-700 bg-fresh-700 text-white' : 'border-ink-200 bg-white text-ink-700 hover:bg-ink-50',
      )}
    >
      {label}
      {count != null && <span className={cn('text-[11px] tabular-nums', active ? 'text-white/80' : 'text-ink-400')}>{count}</span>}
    </button>
  )
}

/** "Brand · 100 gm" with the unit kept left-to-right inside an Arabic line. */
function Meta({ p }: { p: CatalogProduct }) {
  if (!p.brand && !p.unit) return <>{p.category?.name_ar ?? '—'}</>
  return (
    <>
      {p.brand}
      {p.brand && p.unit && ' · '}
      {p.unit && <bdi>{p.unit}</bdi>}
    </>
  )
}

function LibraryCard({ product: p, selected, onSelect, onAdd }: { product: CatalogProduct; selected: boolean; onSelect: () => void; onAdd: () => void }) {
  const t = useT()
  const L = t.grocery.library
  const inStore = p.menu_item_id != null

  return (
    <div className={cn('relative flex flex-col overflow-hidden rounded-2xl border bg-white transition-colors', selected ? 'border-fresh-700' : 'border-ink-200')}>
      {!inStore && (
        <button
          onClick={onSelect}
          aria-label={L.select}
          aria-pressed={selected}
          className={cn('absolute start-2 top-2 z-10 rounded-md bg-white/90 p-1 shadow', selected ? 'text-fresh-700' : 'text-ink-300 hover:text-ink-600')}
        >
          {selected ? <CheckSquare className="size-5" /> : <Square className="size-5" />}
        </button>
      )}
      <div className="aspect-square bg-white p-3">
        {p.image
          ? <img src={p.image} alt="" loading="lazy" decoding="async" className="size-full object-contain" />
          : <div className="flex size-full items-center justify-center rounded-xl bg-fresh-50 text-4xl" aria-hidden>🛒</div>}
      </div>
      <div className="flex flex-1 flex-col p-3 pt-0">
        <div className="line-clamp-2 min-h-10 text-sm font-semibold text-ink-900">{p.name_ar}</div>
        <div className="mt-0.5 truncate text-xs text-ink-500"><Meta p={p} /></div>
        {p.suggested_price != null && (
          <div className="mt-1 text-[11px] text-ink-400">{L.suggested(p.suggested_price)} {t.common.currency}</div>
        )}
        <div className="mt-auto pt-3">
          {inStore ? (
            <span className="flex h-8 items-center justify-center gap-1 rounded-md bg-ok-50 text-[12px] font-semibold text-ok-600">
              <Check className="size-3.5" /> {L.inStore}
            </span>
          ) : (
            <Button size="sm" className="w-full bg-fresh-700 hover:bg-fresh-800" onClick={onAdd}>
              <Plus className="size-4" /> {L.add}
            </Button>
          )}
        </div>
      </div>
    </div>
  )
}

type RowForm = { price: string; compare_at_price: string; stock_quantity: string }

function AddModal({ products, onClose, onAdded }: { products: CatalogProduct[]; onClose: () => void; onAdded: (r: AddResult) => void }) {
  const t = useT()
  const L = t.grocery.library
  const c = t.grocery.catalog
  const single = products.length === 1
  const [error, setError] = useState<string | null>(null)
  const [fieldErrors, setFieldErrors] = useState<Record<string, string>>({})
  const [categoryId, setCategoryId] = useState<string>('')
  const [featured, setFeatured] = useState(false)
  const [forms, setForms] = useState<Record<number, RowForm>>(() => Object.fromEntries(products.map((p) => [p.id, {
    price: p.suggested_price != null ? String(p.suggested_price) : '',
    compare_at_price: '',
    stock_quantity: '',
  }])))

  const { data: storeCategories } = useQuery({
    queryKey: ['menu-categories'],
    queryFn: async () => (await api.get<{ data: MenuCategory[] }>('/merchant/menu/categories')).data.data,
  })

  const set = (id: number, key: keyof RowForm, value: string) => setForms((f) => ({ ...f, [id]: { ...f[id], [key]: value } }))
  const missing = products.filter((p) => forms[p.id]?.price.trim() === '')

  const save = useMutation({
    mutationFn: async () => {
      const items: AddRow[] = products.map((p) => {
        const f = forms[p.id]
        return {
          catalog_product_id: p.id,
          price: Number(f.price),
          compare_at_price: f.compare_at_price === '' ? null : Number(f.compare_at_price),
          stock_quantity: f.stock_quantity === '' ? null : Number(f.stock_quantity),
          is_featured: single ? featured : false,
          menu_category_id: categoryId ? Number(categoryId) : null,
        }
      })
      const out: AddResult = { data: [], skipped: [] }
      // The API takes 50 per call; split larger selections.
      for (let i = 0; i < items.length; i += 50) {
        const res = (await api.post<AddResult>('/merchant/catalog/library/add', { items: items.slice(i, i + 50) })).data
        out.data.push(...res.data)
        out.skipped.push(...res.skipped)
      }
      return out
    },
    onSuccess: onAdded,
    onError: (err) => {
      const errors = (err as { response?: { data?: ApiError } }).response?.data?.errors
      if (errors) {
        // "items.3.price" → the product at index 3.
        const fe: Record<string, string> = {}
        for (const [k, v] of Object.entries(errors)) {
          const m = /^items\.(\d+)\.(\w+)$/.exec(k)
          if (m) fe[`${products[Number(m[1])]?.id}.${m[2]}`] = v[0]
        }
        setFieldErrors(fe)
        if (Object.keys(fe).length === 0) setError(errorMessage(err, t.common.error))
      } else setError(errorMessage(err, t.common.error))
    },
  })

  const selectCls = 'h-10 w-full rounded-lg border border-ink-200 bg-white px-3 text-sm'

  return (
    <Modal
      open
      onClose={onClose}
      title={single ? L.addOne : L.addMany(products.length)}
      footer={
        <>
          <Button variant="secondary" onClick={onClose}>{t.common.cancel}</Button>
          <Button
            className="bg-fresh-700 hover:bg-fresh-800"
            loading={save.isPending}
            disabled={missing.length > 0}
            onClick={() => { setError(null); setFieldErrors({}); save.mutate() }}
          >
            {L.confirmAdd(products.length)}
          </Button>
        </>
      }
    >
      <div className="space-y-4">
        {error && <p className="text-sm text-bad-600">{error}</p>}

        <div className="max-h-[50vh] space-y-3 overflow-y-auto pe-1">
          {products.map((p) => {
            const f = forms[p.id]
            return (
              <div key={p.id} className="flex gap-3 rounded-xl border border-ink-200 p-3">
                <div className="size-16 shrink-0 overflow-hidden rounded-lg bg-fresh-50">
                  {p.image && <img src={p.image} alt="" loading="lazy" className="size-full object-contain" />}
                </div>
                <div className="min-w-0 flex-1">
                  <div className="line-clamp-2 text-sm font-semibold text-ink-900">{p.name_ar}</div>
                  <div className="truncate text-xs text-ink-500"><Meta p={p} /></div>
                  <div className={cn('mt-2 grid gap-2', single ? 'grid-cols-3' : 'grid-cols-2')}>
                    <Input label={c.price} type="number" min={0} step="0.01" value={f.price} autoFocus={single}
                      error={fieldErrors[`${p.id}.price`]} onChange={(e) => set(p.id, 'price', e.target.value)} />
                    <Input label={c.compareAt} type="number" min={0} step="0.01" value={f.compare_at_price}
                      error={fieldErrors[`${p.id}.compare_at_price`]} onChange={(e) => set(p.id, 'compare_at_price', e.target.value)} />
                    {single && (
                      <Input label={c.stock} type="number" min={0} step="1" value={f.stock_quantity}
                        onChange={(e) => set(p.id, 'stock_quantity', e.target.value)} />
                    )}
                  </div>
                </div>
              </div>
            )
          })}
        </div>

        <label className="block">
          <span className="mb-1.5 block text-[13px] font-medium text-ink-700">{c.category}</span>
          <select value={categoryId} onChange={(e) => setCategoryId(e.target.value)} className={selectCls}>
            <option value="">{L.autoCategory}</option>
            {(storeCategories ?? []).map((cat) => <option key={cat.id} value={cat.id}>{cat.name_ar}</option>)}
          </select>
          <span className="mt-1 block text-xs text-ink-500">{L.autoCategoryHint}</span>
        </label>

        {single && (
          <label className="flex items-center gap-2 rounded-lg border border-ink-200 px-3 py-2.5 text-sm text-ink-800">
            <input type="checkbox" checked={featured} onChange={(e) => setFeatured(e.target.checked)} className="size-4 accent-fresh-700" />
            {c.bestSeller}
          </label>
        )}
        {missing.length > 0 && <p className="text-xs text-warn-600">{L.pricesMissing(missing.length)}</p>}
      </div>
    </Modal>
  )
}
