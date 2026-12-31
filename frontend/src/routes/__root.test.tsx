import { describe, it, expect } from 'vitest'
import { render, screen } from '@testing-library/react'
import type { ComponentType } from 'react'
import type { ErrorComponentProps } from '@tanstack/react-router'
import { Route } from './__root'

/**
 * TanStack Router 1.172 types a route error as `unknown`: a loader can throw any value,
 * not only an Error. The root error page must still say what went wrong.
 */
function renderErrorPage(error: unknown) {
  const ErrorPage = Route.options.errorComponent as ComponentType<ErrorComponentProps>
  render(<ErrorPage error={error} reset={() => {}} />)
}

describe('root error page', () => {
  it('shows the message of a thrown Error', () => {
    renderErrorPage(new Error('session not found'))
    expect(screen.getByText('session not found')).toBeInTheDocument()
  })

  it('shows a thrown value that is not an Error', () => {
    renderErrorPage('backend unreachable')
    expect(screen.getByText('backend unreachable')).toBeInTheDocument()
  })
})
